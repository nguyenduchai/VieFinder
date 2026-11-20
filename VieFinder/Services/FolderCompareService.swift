import Darwin
import Foundation

/// Read-only recursive metadata snapshots. Directory descriptors anchor child
/// traversal; neither directory symlinks nor special files are opened as content.
actor FolderCompareService: FolderComparing {
    private let hasher: any HashProviding
    init(hasher: any HashProviding = HashService()) { self.hasher = hasher }

    func compare(_ left: URL, _ right: URL, progress: @escaping @Sendable (FolderCompareProgress) async -> Void) async throws -> FolderComparison {
        await progress(FolderCompareProgress(message: String(localized: "Reading left folder metadata…")))
        let a = try scan(left)
        try Task.checkCancellation()
        await progress(FolderCompareProgress(message: String(localized: "Reading right folder metadata…"), entries: a.count))
        let b = try scan(right)
        try Task.checkCancellation()
        let keys = Set(a.keys).union(b.keys)
        var rows: [FolderCompareRow] = []; rows.reserveCapacity(keys.count)
        for key in keys {
            try Task.checkCancellation()
            let l = a[key], r = b[key]
            let status: FolderCompareStatus
            let detail: String
            if l == nil { status = .onlyRight; detail = String(localized: "Present only in the right snapshot.") }
            else if r == nil { status = .onlyLeft; detail = String(localized: "Present only in the left snapshot.") }
            else if l?.kind != r?.kind { status = .different; detail = String(localized: "Entry types differ.") }
            else if l?.kind == .directory { status = .same; detail = String(localized: "Both are folders; inspect their child rows. No recursive content-identity claim.") }
            else if l?.kind != .file { status = .unavailable; detail = String(localized: "Symbolic links and special items are listed but not followed or content-compared.") }
            else if l?.size == r?.size && l?.stamp.modifiedSeconds == r?.stamp.modifiedSeconds && l?.stamp.modifiedNanoseconds == r?.stamp.modifiedNanoseconds {
                status = .same; detail = String(localized: "Size and modification time match. Content has not been hashed.")
            } else { status = .different; detail = String(localized: "Size or modification time differs. Content has not been hashed.") }
            rows.append(FolderCompareRow(relativePath: l?.relativePath ?? r?.relativePath ?? "", left: l, right: r, metadataStatus: status, status: status, detail: detail))
        }
        rows.sort {
            let order = $0.relativePath.localizedStandardCompare($1.relativePath)
            return order == .orderedSame ? $0.id.lexicographicallyPrecedes($1.id) : order == .orderedAscending
        }
        return FolderComparison(leftRoot: left, rightRoot: right, scannedAt: Date(), rows: rows)
    }

    func hash(_ row: FolderCompareRow, in comparison: FolderComparison,
              progress: @escaping @Sendable (FolderCompareProgress) async -> Void) async throws -> FolderCompareRow {
        guard let l = row.left, let r = row.right, row.canHash else { throw HashFailure.regularFileRequired }
        try validate(l, root: comparison.leftRoot); try validate(r, root: comparison.rightRoot)
        let a = try await hasher.hash(comparison.leftRoot.appendingPathComponent(row.relativePath), algorithm: .sha256) { value in
            await progress(FolderCompareProgress(message: String(localized: "SHA-256 left: ") + row.relativePath, hash: value))
        }
        let b = try await hasher.hash(comparison.rightRoot.appendingPathComponent(row.relativePath), algorithm: .sha256) { value in
            await progress(FolderCompareProgress(message: String(localized: "SHA-256 right: ") + row.relativePath, hash: value))
        }
        try Task.checkCancellation()
        try validate(l, root: comparison.leftRoot); try validate(r, root: comparison.rightRoot)
        for (hash, entry) in [(a, l), (b, r)] {
            guard hash.algorithm == .sha256, hash.byteCount == entry.size, hash.hex.count == 64,
                  hash.hex.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw FolderCompareFailure.invalidHash }
        }
        var result = row
        result.leftSHA256 = a.hex; result.rightSHA256 = b.hex; result.hashedAt = Date()
        result.status = a.hex == b.hex ? .same : .different
        result.detail = a.hex == b.hex ? String(localized: "SHA-256 content matches at the recorded time; metadata may differ.") : String(localized: "SHA-256 content differs at the recorded time.")
        return result
    }

    // Shared read-only traversal for the Phase 12 tool; comparison semantics stay unchanged.
    func metadataSnapshot(_ root: URL, maximumEntries: Int = Int.max) throws -> [CompareEntry] { Array(try scan(root, maximumEntries: maximumEntries).values) }
    func validateSnapshotEntry(_ entry: CompareEntry, root: URL) throws { try validate(entry, root: root) }

    private func scan(_ root: URL, maximumEntries: Int = Int.max) throws -> [Data: CompareEntry] {
        guard root.isFileURL else { throw FolderCompareFailure.invalidRoot }
        let fd = try openRoot(root); defer { close(fd) }
        var entries: [Data: CompareEntry] = [:]
        try walk(fd, root: root, components: [], entries: &entries, maximumEntries: maximumEntries)
        return entries
    }

    private func walk(_ fd: Int32, root: URL, components: [String], entries: inout [Data: CompareEntry], maximumEntries: Int) throws {
        try Task.checkCancellation()
        guard components.count < 128 else { throw FolderCompareFailure.depth }
        let initial = try descriptorStamp(fd)
        // fdopendir owns its duplicate, while the anchored original remains usable by openat.
        let duplicate = dup(fd)
        guard duplicate >= 0 else { throw posix() }
        guard let directory = fdopendir(duplicate) else { close(duplicate); throw posix() }
        defer { closedir(directory) }
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let pointer = readdir(directory) else {
                if errno != 0 { throw posix() }; break
            }
            var value = pointer.pointee
            let capacity = Int(value.d_namlen) + 1
            guard let name = withUnsafePointer(to: &value.d_name, { p in
                p.withMemoryRebound(to: CChar.self, capacity: capacity) { String(validatingCString: $0) }
            }) else { throw FolderCompareFailure.invalidName }
            if name == "." || name == ".." { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw posix() }
            let path = (components + [name]).joined(separator: "/")
            let entry = makeEntry(path, info)
            guard entries.count < maximumEntries else { throw CocoaError(.fileReadTooLarge) }
            entries[Data(path.utf8)] = entry
            if entry.kind == .directory {
                let url = root.appendingPathComponent(path)
                try requireLocalDirectory(url)
                let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard child >= 0 else { throw posix() }
                do {
                    defer { close(child) }
                    guard try descriptorStamp(child) == entry.stamp else { throw FolderCompareFailure.changed }
                    try walk(child, root: root, components: components + [name], entries: &entries, maximumEntries: maximumEntries)
                }
            }
        }
        guard try descriptorStamp(fd) == initial else { throw FolderCompareFailure.changed }
    }

    private func validate(_ entry: CompareEntry, root: URL) throws {
        try Task.checkCancellation()
        var fd = try openRoot(root); defer { close(fd) }
        let components = entry.relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty, components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw FolderCompareFailure.changed }
        for name in components.dropLast() {
            let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { throw FolderCompareFailure.changed }
            close(fd); fd = child
        }
        guard let leaf = components.last else { throw FolderCompareFailure.changed }
        var info = stat()
        guard fstatat(fd, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0,
              makeEntry(entry.relativePath, info) == entry else { throw FolderCompareFailure.changed }
    }

    private func requireLocalDirectory(_ url: URL) throws {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let cloud = CloudFileState.read(try fresh.resourceValues(forKeys: CloudFileState.keys))
        guard cloud == nil || cloud == .availableLocally || cloud == .downloadedNeedsUpdate else { throw FolderCompareFailure.invalidRoot }
    }
    private func openRoot(_ url: URL) throws -> Int32 {
        guard url.isFileURL else { throw FolderCompareFailure.invalidRoot }
        try requireLocalDirectory(url)
        let fd = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw posix() }; return fd
    }
    private func descriptorStamp(_ fd: Int32) throws -> FileEntryStamp {
        var value = stat(); guard fstat(fd, &value) == 0 else { throw posix() }; return makeEntry("", value).stamp
    }
    private func makeEntry(_ path: String, _ value: stat) -> CompareEntry {
        let kind: CompareEntryKind
        switch value.st_mode & S_IFMT { case S_IFREG: kind = .file; case S_IFDIR: kind = .directory; case S_IFLNK: kind = .symbolicLink; default: kind = .other }
        let stamp = FileEntryStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
            modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
            changedSeconds: value.st_ctimespec.tv_sec, changedNanoseconds: value.st_ctimespec.tv_nsec)
        return CompareEntry(relativePath: path, kind: kind, stamp: stamp)
    }
    private func posix() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
