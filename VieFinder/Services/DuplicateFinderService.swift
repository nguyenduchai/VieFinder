import Foundation

/// Explicit read-only detection. Metadata candidates never read contents. Exact
/// mode hashes same-size, distinct physical files regardless of their names.
actor DuplicateFinderService: DuplicateFinding {
    private let tree: FolderCompareService
    private let hasher: any HashProviding
    init(tree: FolderCompareService = FolderCompareService(), hasher: any HashProviding = HashService()) {
        self.tree = tree; self.hasher = hasher
    }

    func find(in root: URL, mode: DuplicateDetectionMode,
              progress: @escaping @Sendable (DuplicateScanProgress) async -> Void) async throws -> DuplicateScan {
        do { return try await scan(root, mode: mode, progress: progress) }
        catch let error as FolderCompareFailure { throw DuplicateScanFailure.tree(error) }
    }

    private func scan(_ root: URL, mode: DuplicateDetectionMode,
                      progress: @escaping @Sendable (DuplicateScanProgress) async -> Void) async throws -> DuplicateScan {
        try Task.checkCancellation()
        await progress(DuplicateScanProgress(message: String(localized: "Reading folder metadata…")))
        let entries = try await tree.metadataSnapshot(root)
        try Task.checkCancellation()
        let regular = entries.filter { $0.kind == .file }.sorted(by: pathOrder)
        var identities: Set<FileIdentity> = []
        var files: [CompareEntry] = []
        for entry in regular {
            try Task.checkCancellation()
            guard entry.stamp.size >= 0 else { throw DuplicateScanFailure.invalidMetadata }
            if identities.insert(FileIdentity(device: Int64(entry.stamp.device), inode: UInt64(entry.stamp.inode))).inserted { files.append(entry) }
        }
        var groups: [DuplicateGroup] = []
        var hashed = 0
        if mode == .candidates {
            let buckets = Dictionary(grouping: files) { CandidateKey(name: Data(($0.relativePath.split(separator: "/").last.map(String.init) ?? "").utf8), size: $0.stamp.size) }
            groups = buckets.values.filter { $0.count > 1 }.map { DuplicateGroup(files: $0, sha256: nil) }
        } else {
            // A filename heuristic must never exclude differently named exact duplicates.
            let buckets = Dictionary(grouping: files, by: { $0.stamp.size })
            let toHash = buckets.values.filter { $0.count > 1 }.flatMap { $0 }.sorted(by: pathOrder)
            var digests: [DigestKey: [CompareEntry]] = [:]
            for (index, entry) in toHash.enumerated() {
                try Task.checkCancellation()
                try await tree.validateSnapshotEntry(entry, root: root)
                let value = try await hasher.hash(root.appendingPathComponent(entry.relativePath), algorithm: .sha256) { value in
                    await progress(DuplicateScanProgress(message: String(localized: "SHA-256: ") + entry.relativePath, fileIndex: index + 1, fileCount: toHash.count, hash: value))
                }
                try Task.checkCancellation()
                try await tree.validateSnapshotEntry(entry, root: root)
                guard value.algorithm == .sha256, value.byteCount == entry.stamp.size,
                      value.hex.count == 64, value.hex.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw DuplicateScanFailure.invalidHash }
                digests[DigestKey(size: entry.stamp.size, hex: value.hex), default: []].append(entry)
                hashed += 1
            }
            // Recheck early members after all later reads; a changed tree must
            // not leave an older exact group or a false "no duplicates" result.
            for entry in toHash { try Task.checkCancellation(); try await tree.validateSnapshotEntry(entry, root: root) }
            groups = digests.filter { $0.value.count > 1 }.map { DuplicateGroup(files: $0.value, sha256: $0.key.hex) }
        }
        try Task.checkCancellation()
        groups.sort { pathOrder($0.files[0], $1.files[0]) }
        return DuplicateScan(root: root, mode: mode, completedAt: Date(), filesScanned: regular.count,
            aliasesOmitted: regular.count - files.count, nonregularOmitted: entries.filter { $0.kind != .file && $0.kind != .directory }.count,
            filesHashed: hashed, groups: groups)
    }

    private struct FileIdentity: Hashable { let device: Int64; let inode: UInt64 }
    private struct CandidateKey: Hashable { let name: Data; let size: Int64 }
    private struct DigestKey: Hashable { let size: Int64; let hex: String }
    private func pathOrder(_ a: CompareEntry, _ b: CompareEntry) -> Bool {
        let order = a.relativePath.localizedStandardCompare(b.relativePath)
        return order == .orderedSame ? Data(a.relativePath.utf8).lexicographicallyPrecedes(Data(b.relativePath.utf8)) : order == .orderedAscending
    }
}
