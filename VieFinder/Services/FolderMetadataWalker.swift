import Darwin
import Foundation

enum CompareEntryKind: String, Sendable { case file = "File", directory = "Folder", symbolicLink = "Symbolic link", other = "Special item" }

/// One entry of a read-only metadata snapshot.
struct CompareEntry: Equatable, Sendable {
    let relativePath: String
    let kind: CompareEntryKind
    let stamp: FileEntryStamp
    var size: Int64? { kind == .file ? stamp.size : nil }
    var modified: Date { Date(timeIntervalSince1970: Double(stamp.modifiedSeconds) + Double(stamp.modifiedNanoseconds) / 1e9) }
}

enum FolderWalkFailure: LocalizedError {
    case invalidRoot, changed, depth, invalidName
    var errorDescription: String? {
        switch self {
        case .invalidRoot: String(localized: "Choose a regular local folder. A symbolic link or a nonlocal cloud folder cannot be searched.")
        case .changed: String(localized: "An entry changed or became unavailable during the search. Search again.")
        case .depth: String(localized: "The directory nesting exceeds the safe search depth. Choose a smaller folder.")
        case .invalidName: String(localized: "A filename cannot be represented as UTF-8. The search is incomplete; no result was published.")
        }
    }
}

/// Read-only recursive metadata snapshots for Search. Directory descriptors anchor
/// child traversal; neither directory symlinks nor special files are opened as content.
actor FolderMetadataWalker {
    func metadataSnapshot(_ root: URL, maximumEntries: Int = Int.max) throws -> [CompareEntry] { Array(try scan(root, maximumEntries: maximumEntries).values) }
    func validateSnapshotEntry(_ entry: CompareEntry, root: URL) throws { try validate(entry, root: root) }

    private func scan(_ root: URL, maximumEntries: Int = Int.max) throws -> [Data: CompareEntry] {
        guard root.isFileURL else { throw FolderWalkFailure.invalidRoot }
        let fd = try openRoot(root); defer { close(fd) }
        var entries: [Data: CompareEntry] = [:]
        try walk(fd, root: root, components: [], entries: &entries, maximumEntries: maximumEntries)
        return entries
    }

    private func walk(_ fd: Int32, root: URL, components: [String], entries: inout [Data: CompareEntry], maximumEntries: Int) throws {
        try Task.checkCancellation()
        guard components.count < 128 else { throw FolderWalkFailure.depth }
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
            }) else { throw FolderWalkFailure.invalidName }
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
                    guard try descriptorStamp(child) == entry.stamp else { throw FolderWalkFailure.changed }
                    try walk(child, root: root, components: components + [name], entries: &entries, maximumEntries: maximumEntries)
                }
            }
        }
        guard try descriptorStamp(fd) == initial else { throw FolderWalkFailure.changed }
    }

    private func validate(_ entry: CompareEntry, root: URL) throws {
        try Task.checkCancellation()
        var fd = try openRoot(root); defer { close(fd) }
        let components = entry.relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty, components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw FolderWalkFailure.changed }
        for name in components.dropLast() {
            let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { throw FolderWalkFailure.changed }
            close(fd); fd = child
        }
        guard let leaf = components.last else { throw FolderWalkFailure.changed }
        var info = stat()
        guard fstatat(fd, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0,
              makeEntry(entry.relativePath, info) == entry else { throw FolderWalkFailure.changed }
    }

    private func requireLocalDirectory(_ url: URL) throws {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let cloud = CloudFileState.read(try fresh.resourceValues(forKeys: CloudFileState.keys))
        guard cloud == nil || cloud == .availableLocally || cloud == .downloadedNeedsUpdate else { throw FolderWalkFailure.invalidRoot }
    }
    private func openRoot(_ url: URL) throws -> Int32 {
        guard url.isFileURL else { throw FolderWalkFailure.invalidRoot }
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
