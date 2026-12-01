import Foundation

/// Reuses the established anchored no-follow metadata walker. Never reads file content.
actor FileSearchService: FileSearching {
    private let tree: FolderMetadataWalker
    init(tree: FolderMetadataWalker = FolderMetadataWalker()) { self.tree = tree }

    func search(_ request: FileSearchRequest, progress: @escaping @Sendable (FileSearchProgress) async -> Void) async throws -> FileSearchSnapshot {
        try Task.checkCancellation()
        let query = try request.query.normalized()
        let roots = try distinctRoots(request.roots)
        let lower = query.modifiedFromDay
        let upper = query.modifiedThroughDay.flatMap { FileSearchQuery.calendar.date(byAdding: .day, value: 1, to: $0) }
        guard query.modifiedThroughDay == nil || upper != nil else { throw FileSearchFailure(String(localized: "The last modified date is outside the supported range.")) }
        var hits: [Data: FileSearchHit] = [:], count = 0
        for (index, root) in roots.enumerated() {
            try Task.checkCancellation()
            await progress(FileSearchProgress(root: root, rootIndex: index + 1, rootCount: roots.count, entriesScanned: count))
            let entries: [CompareEntry]
            do { entries = try await tree.metadataSnapshot(root) }
            catch is CancellationError { throw CancellationError() }
            catch { throw FileSearchFailure(String(localized: "Search incomplete at \(root.path): \(error.localizedDescription) No partial results were published. Check access/availability, then search again.")) }
            for entry in entries {
                try Task.checkCancellation(); count += 1
                if matches(entry, query: query, lower: lower, upper: upper) {
                    let hit = FileSearchHit(root: root, entry: entry); hits[hit.id] = hit
                }
            }
        }
        try Task.checkCancellation()
        let result = hits.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.lexicographicallyPrecedes($1.id) : order == .orderedAscending
        }
        return FileSearchSnapshot(roots: roots, query: query, completedAt: Date(), entriesScanned: count, hits: result)
    }

    func validate(_ hit: FileSearchHit) async throws {
        do { try await tree.validateSnapshotEntry(hit.entry, root: hit.root) }
        catch { throw FileSearchFailure(String(localized: "The result changed or is unavailable. Search again before showing it in a pane. ") + error.localizedDescription) }
    }

    private func distinctRoots(_ input: [URL]) throws -> [URL] {
        guard !input.isEmpty, input.allSatisfy({ $0.isFileURL && $0.path.hasPrefix("/") }) else {
            throw FileSearchFailure(String(localized: "Open a folder in a Workspace pane first. Search uses only those folder roots and their existing permissions."))
        }
        let normalized: [URL] = input.map { $0.standardizedFileURL }
        let sorted: [URL] = normalized.sorted { a, b in
            let leftDepth = a.pathComponents.count, rightDepth = b.pathComponents.count
            if leftDepth == rightDepth { return a.path < b.path }
            return leftDepth < rightDepth
        }
        var roots: [URL] = []
        for url in sorted where !roots.contains(where: { url.pathComponents.starts(with: $0.pathComponents) }) { roots.append(url) }
        return roots
    }
    private func matches(_ entry: CompareEntry, query: FileSearchQuery, lower: Date?, upper: Date?) -> Bool {
        if query.kind == .files && entry.kind != .file { return false }
        if query.kind == .folders && entry.kind != .directory { return false }
        let name = (entry.relativePath as NSString).lastPathComponent
        if !query.filename.isEmpty && name.range(of: query.filename, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")) == nil { return false }
        if !query.fileExtension.isEmpty {
            guard entry.kind != .directory, (name as NSString).pathExtension.compare(query.fileExtension, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")) == .orderedSame else { return false }
        }
        if let minimum = query.minimumBytes { guard let size = entry.size, size >= minimum else { return false } }
        if let maximum = query.maximumBytes { guard let size = entry.size, size <= maximum else { return false } }
        if let lower, entry.modified < lower { return false }
        if let upper, entry.modified >= upper { return false }
        return true
    }
}
