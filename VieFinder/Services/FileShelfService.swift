import Darwin
import Foundation

/// Metadata references only. Collection never copies, downloads or changes a source.
actor FileShelfService: FileShelfChecking {
    func capture(_ urls: [URL]) async throws -> [FileShelfEntry] {
        guard urls.count <= 1_000 else { throw FileShelfFailure(String(localized: "Collect at most 1,000 items on the File Shelf.")) }
        var seen: Set<Data> = []
        var entries: [FileShelfEntry] = []
        for url in urls {
            try Task.checkCancellation()
            let id = Data(url.path.utf8)
            guard seen.insert(id).inserted else { continue }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            entries.append(FileShelfEntry(url: url, stamp: try stamp(url)))
        }
        return entries
    }

    func validate(_ entry: FileShelfEntry) async throws {
        try Task.checkCancellation()
        guard try stamp(entry.url) == entry.stamp else {
            throw FileShelfFailure(String(localized: "“\(entry.name)” changed or was replaced after collection. Remove the reference and collect the intended item again."))
        }
        var url = entry.url; url.removeAllCachedResourceValues()
        let values = try url.resourceValues(forKeys: CloudFileState.keys)
        if let state = CloudFileState.read(values), state != .availableLocally && state != .downloadedNeedsUpdate {
            throw FileShelfFailure(String(localized: "“\(entry.name)” is not confirmed locally available. Reveal it and explicitly download it before transferring."))
        }
    }

    private func stamp(_ url: URL) throws -> FileEntryStamp {
        guard url.isFileURL, url.path.hasPrefix("/"), url.path != "/" else { throw FileShelfFailure(String(localized: "Choose an item inside a folder.")) }
        var value = stat()
        let result = url.withUnsafeFileSystemRepresentation { path in path.map { lstat($0, &value) } ?? -1 }
        guard result == 0 else { throw FileShelfFailure(String(localized: "“\(url.lastPathComponent)” is unavailable. Check its location and access, then collect it again.")) }
        let type = value.st_mode & S_IFMT
        guard type == S_IFREG || type == S_IFDIR || type == S_IFLNK else { throw FileShelfFailure(String(localized: "Special filesystem entries cannot be collected.")) }
        return FileEntryStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
            modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
            changedSeconds: value.st_ctimespec.tv_sec, changedNanoseconds: value.st_ctimespec.tv_nsec)
    }
}

/// The existing operation engine still owns policy, Evidence, staging, conflicts
/// and commits. Recheck the collected identity before every attempt and Retry.
actor ShelfFileOperationsService: FileOperationsProviding {
    private let base: any FileOperationsProviding
    private let checker: any FileShelfChecking
    private let entries: [FileShelfEntry]
    init(base: any FileOperationsProviding, entries: [FileShelfEntry], checker: any FileShelfChecking = FileShelfService()) {
        self.base = base; self.entries = entries; self.checker = checker
    }
    private func validate(_ operation: FileOperation) async throws {
        guard let source = operation.source, let entry = entries.first(where: { $0.url == source }) else {
            throw FileShelfFailure(String(localized: "The source does not match the reviewed File Shelf reference."))
        }
        try await checker.validate(entry)
    }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        try await validate(operation)
        return try await base.perform(operation, choice: choice, expected: expected)
    }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult {
        try await validate(operation)
        return try await base.perform(operation, choice: choice, expected: expected, progress: progress)
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction {
        try await base.dropAction(for: sources, to: destination, forceCopy: forceCopy)
    }
}
