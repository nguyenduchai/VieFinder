import VieFinderArchive
import Darwin
import Foundation

/// Only the macOS-shipped ZIP/TAR/GZIP readers are enabled. Never use the disk
/// extractor: member paths, output descriptors, modes and byte limits are ours.
actor ArchiveService: ArchiveProviding {
    private let authorize: DocumentWriteAuthorization
    private let walker = FolderCompareService()
    init(authorize: @escaping DocumentWriteAuthorization = { _ in }) { self.authorize = authorize }

    func inspect(_ url: URL) throws -> ArchiveSnapshot {
        let file = try DocumentReadFile(url, maximum: DocumentLimits.archiveBytes)
        let (reader, raw) = try open(file); defer { archive_read_free(reader) }
        var members: [ArchiveMember] = [], paths = ArchivePaths(), total: Int64 = 0, headers = 0
        while let entry = try next(reader) {
            headers += 1
            guard headers <= DocumentLimits.entries else { throw DocumentToolFailure(String(localized: "The archive exceeds 10,000 entry headers, including root-directory headers.")) }
            try Task.checkCancellation(); try file.verify()
            let value = try member(entry, rawName: raw ? url.deletingPathExtension().lastPathComponent : nil)
            if value.path == "." && value.isDirectory { continue }
            try paths.add(value)
            guard members.count < DocumentLimits.entries else { throw DocumentToolFailure(String(localized: "The archive exceeds 10,000 entries.")) }
            if let size = value.size { total += size }
            guard total <= DocumentLimits.expandedBytes else { throw DocumentToolFailure(String(localized: "The archive's declared output exceeds 4 GiB.")) }
            members.append(value)
            // A standalone GZIP has no reliable size header. Listing does not
            // inflate its entire payload; extraction counts actual bytes.
            if raw { break }
            try check(archive_read_data_skip(reader), reader)
        }
        try file.verify()
        return ArchiveSnapshot(input: file.input, format: raw ? "GZIP" : archive_format_name(reader).map { String(cString: $0) } ?? "Archive", members: members)
    }
    func extract(_ snapshot: ArchiveSnapshot, selected: Set<String>, directory: URL, name: String,
                 progress: @escaping @Sendable (String) async -> Void) async throws -> URL {
        guard !selected.isEmpty, selected.allSatisfy({ key in snapshot.members.contains { $0.path == key || $0.path.hasPrefix(key + "/") } }) else { throw DocumentToolFailure(String(localized: "Select archive members to extract.")) }
        // Re-list and compare all entries before creating an output tree.
        let current = try inspect(snapshot.input.url)
        guard current == snapshot else { throw DocumentToolFailure(String(localized: "The archive changed. Browse it again.")) }
        let file = try DocumentReadFile(snapshot.input.url, maximum: DocumentLimits.archiveBytes, expected: snapshot.input)
        try await authorize(directory.appendingPathComponent(name)); try Task.checkCancellation()
        let output = try DocumentOutput(directory: directory, name: name, isDirectory: true)
        let (reader, raw) = try open(file); defer { archive_read_free(reader) }
        var total: Int64 = 0, processed = 0
        while let entry = try next(reader) {
            try Task.checkCancellation(); try file.verify()
            let value = try member(entry, rawName: raw ? snapshot.input.url.deletingPathExtension().lastPathComponent : nil)
            if value.path == "." && value.isDirectory { continue }
            guard processed < snapshot.members.count, snapshot.members[processed] == value else { throw DocumentToolFailure(String(localized: "Archive entries changed during extraction.")) }
            processed += 1
            let wanted = selected.contains { value.path == $0 || value.path.hasPrefix($0 + "/") }
            if wanted {
                await progress(String(localized: "Extracting \(processed)/\(snapshot.members.count): \(value.path)"))
                let target = output.payload.appendingPathComponent(value.path)
                let parent = value.isDirectory ? target : target.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                if !value.isDirectory {
                    let fd = Darwin.open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
                    guard fd >= 0 else { throw DocumentReadFile.posix() }
                    do {
                        defer { Darwin.close(fd) }
                        var buffer = [UInt8](repeating: 0, count: 1_048_576), size: Int64 = 0
                        while true {
                            try Task.checkCancellation()
                            let n = archive_read_data(reader, &buffer, buffer.count)
                            guard n >= 0 else { throw failure(reader) }; if n == 0 { break }
                            size += Int64(n); total += Int64(n)
                            guard total <= DocumentLimits.expandedBytes, size <= DocumentLimits.expandedBytes,
                                  value.size.map({ size <= $0 }) ?? true else { throw DocumentToolFailure(String(localized: "The actual extracted data exceeds the 4 GiB limit or declared entry size.")) }
                            try DocumentOutput.write(Data(buffer.prefix(n)), to: fd)
                        }
                        guard value.size.map({ size == $0 }) ?? true else { throw DocumentToolFailure(String(localized: "An archive member is truncated.")) }
                        guard fsync(fd) == 0 else { throw DocumentReadFile.posix() }
                    }
                }
            }
            if raw { break }
            try check(archive_read_data_skip(reader), reader)
        }
        guard processed == snapshot.members.count else { throw DocumentToolFailure(String(localized: "The archive ended before every reviewed member was found.")) }
        try file.verify(); try await authorize(output.url); try file.verify()
        return try output.commit()
    }
    private struct ZIPItem {
        let path: String
        let url: URL
        let isDirectory: Bool
        let stamp: OCRFingerprint
        let root: URL?
        let entry: CompareEntry?
    }
    func createZIP(_ urls: [URL], directory: URL, name: String,
                   progress: @escaping @Sendable (String) async -> Void) async throws -> URL {
        guard (1...100).contains(urls.count), Set(urls).count == urls.count, urls.allSatisfy(DocumentReadFile.validInputURL), name.lowercased().hasSuffix(".zip") else { throw DocumentToolFailure(String(localized: "Choose 1–100 distinct files/folders and a new .zip output name.")) }
        var inputs: [ZIPItem] = [], paths = ArchivePaths(), total: Int64 = 0
        for url in urls {
            try Task.checkCancellation(); try DocumentReadFile.local(url)
            var info = stat(); guard lstat(url.path, &info) == 0 else { throw DocumentReadFile.posix() }
            let isDirectory = info.st_mode & S_IFMT == S_IFDIR
            guard isDirectory || info.st_mode & S_IFMT == S_IFREG else { throw DocumentToolFailure(String(localized: "ZIP creation refuses links and special entries.")) }
            if isDirectory, storageContains(url.resolvingSymlinksInPath(), directory.resolvingSymlinksInPath()) { throw DocumentToolFailure(String(localized: "Choose an output directory outside the folders being archived.")) }
            let root = ZIPItem(path: url.lastPathComponent, url: url, isDirectory: isDirectory, stamp: DocumentReadFile.stamp(info), root: nil, entry: nil)
            try ArchivePaths.validate(root.path)
            inputs.append(root)
            guard inputs.count <= DocumentLimits.entries else { throw DocumentToolFailure(String(localized: "ZIP creation exceeds 10,000 entries.")) }
            if isDirectory {
                let entries = try await walker.metadataSnapshot(url, maximumEntries: DocumentLimits.entries)
                for entry in entries.sorted(by: { $0.relativePath < $1.relativePath }) {
                    guard entry.kind == .file || entry.kind == .directory else { throw DocumentToolFailure(String(localized: "A ZIP input tree contains a symbolic link or special entry. No archive was committed.")) }
                    var s = stat(); let child = url.appendingPathComponent(entry.relativePath)
                    guard lstat(child.path, &s) == 0 else { throw DocumentReadFile.posix() }
                    inputs.append(ZIPItem(path: url.lastPathComponent + "/" + entry.relativePath, url: child, isDirectory: entry.kind == .directory, stamp: DocumentReadFile.stamp(s), root: url, entry: entry))
                    guard inputs.count <= DocumentLimits.entries else { throw DocumentToolFailure(String(localized: "ZIP creation exceeds 10,000 entries.")) }
                }
            }
        }
        for item in inputs {
            let member = ArchiveMember(path: item.path, isDirectory: item.isDirectory, size: item.isDirectory ? nil : item.stamp.size)
            try paths.add(member); if !item.isDirectory { total += item.stamp.size }
            guard total <= DocumentLimits.expandedBytes else { throw DocumentToolFailure(String(localized: "ZIP creation exceeds 4 GiB of input data.")) }
        }
        try await authorize(directory.appendingPathComponent(name)); try Task.checkCancellation()
        let output = try DocumentOutput(directory: directory, name: name, isDirectory: false), fd = try output.createFile()
        defer { Darwin.close(fd) }
        guard let writer = archive_write_new() else { throw DocumentToolFailure(String(localized: "The system ZIP writer is unavailable.")) }
        defer { archive_write_free(writer) }
        try check(archive_write_set_format_zip(writer), writer)
        try check(archive_write_set_format_option(writer, "zip", "hdrcharset", "UTF-8"), writer)
        try check(archive_write_open_fd(writer, fd), writer)
        for (index, item) in inputs.enumerated() {
            try Task.checkCancellation(); try await validate(item)
            await progress(String(localized: "Writing ZIP entry \(index + 1)/\(inputs.count): \(item.path)"))
            guard let entry = archive_entry_new() else { throw DocumentToolFailure(String(localized: "Unable to allocate a ZIP entry.")) }
            do {
                defer { archive_entry_free(entry) }
                archive_entry_set_pathname_utf8(entry, item.path); archive_entry_set_filetype(entry, UInt32(item.isDirectory ? S_IFDIR : S_IFREG))
                archive_entry_set_perm(entry, item.isDirectory ? 0o700 : 0o600); archive_entry_set_size(entry, item.isDirectory ? 0 : item.stamp.size)
                try check(archive_write_header(writer, entry), writer)
                if !item.isDirectory {
                    let file = try DocumentReadFile(item.url, maximum: DocumentLimits.expandedBytes, expected: DocumentInput(url: item.url, stamp: item.stamp))
                    var buffer = [UInt8](repeating: 0, count: 1_048_576), offset: Int64 = 0
                    while offset < item.stamp.size {
                        try Task.checkCancellation(); try file.verify()
                        let n = pread(file.fd, &buffer, min(buffer.count, Int(item.stamp.size - offset)), off_t(offset))
                        if n < 0 && errno == EINTR { continue }; guard n > 0 else { throw DocumentReadFile.posix() }
                        try buffer.withUnsafeBytes { raw in
                            var sent = 0
                            while sent < n {
                                let count = archive_write_data(writer, raw.baseAddress?.advanced(by: sent), n - sent)
                                guard count > 0 else { throw failure(writer) }; sent += count
                            }
                        }
                        offset += Int64(n)
                    }
                    try file.verify()
                }
                try check(archive_write_finish_entry(writer), writer)
            }
        }
        try check(archive_write_close(writer), writer)
        guard fsync(fd) == 0 else { throw DocumentReadFile.posix() }
        for item in inputs { try await validate(item) }
        try await authorize(output.url)
        for item in inputs { try await validate(item) }
        return try output.commit()
    }
    private func validate(_ item: ZIPItem) async throws {
        if let root = item.root, let entry = item.entry { try await walker.validateSnapshotEntry(entry, root: root) }
        try DocumentReadFile.local(item.url)
        var s = stat()
        guard lstat(item.url.path, &s) == 0, s.st_mode & S_IFMT == (item.isDirectory ? S_IFDIR : S_IFREG),
              DocumentReadFile.stamp(s) == item.stamp else { throw DocumentToolFailure(String(localized: "A ZIP input changed. No archive was committed.")) }
    }
    private func open(_ file: DocumentReadFile) throws -> (OpaquePointer, Bool) {
        guard let reader = archive_read_new() else { throw DocumentToolFailure(String(localized: "The system archive reader is unavailable.")) }
        do {
            var magic: UInt16 = 0
            let n = pread(file.fd, &magic, 2, 0), raw = n == 2 && magic == 0x8b1f && !["tgz", "tar"].contains(file.input.url.pathExtension.lowercased()) && !file.input.url.lastPathComponent.lowercased().hasSuffix(".tar.gz")
            try check(archive_read_support_filter_gzip(reader), reader)
            if raw { try check(archive_read_support_format_raw(reader), reader) }
            else { try check(archive_read_support_format_zip(reader), reader); try check(archive_read_support_format_tar(reader), reader) }
            guard lseek(file.fd, 0, SEEK_SET) >= 0 else { throw DocumentReadFile.posix() }
            try check(archive_read_open_fd(reader, file.fd, 65_536), reader)
            return (reader, raw)
        } catch { archive_read_free(reader); throw error }
    }
    private func next(_ reader: OpaquePointer) throws -> OpaquePointer? {
        var entry: OpaquePointer?; let code = archive_read_next_header(reader, &entry)
        if code == 1 { return nil }; try check(code, reader)
        guard let entry else { throw DocumentToolFailure(String(localized: "The archive header is missing.")) }; return entry
    }
    private func member(_ entry: OpaquePointer, rawName: String?) throws -> ArchiveMember {
        guard let name = rawName ?? archive_entry_pathname_utf8(entry).flatMap({ String(validatingCString: $0) }),
              archive_entry_hardlink(entry) == nil, archive_entry_symlink(entry) == nil, archive_entry_is_encrypted(entry) == 0 else {
            throw DocumentToolFailure(String(localized: "Encrypted entries, links or invalid UTF-8 archive names are unsupported."))
        }
        guard !name.hasPrefix("/") else { throw DocumentToolFailure(String(localized: "Absolute archive paths are refused.")) }
        let type = archive_entry_filetype(entry), directory = type == S_IFDIR
        guard directory || type == S_IFREG else { throw DocumentToolFailure(String(localized: "The archive contains a special entry. No extraction is allowed.")) }
        var path = name
        while path.hasPrefix("./") { path.removeFirst(2) }
        if directory { while path.hasSuffix("/") { path.removeLast() } }
        if path.isEmpty && directory { path = "." }
        if path != "." { try ArchivePaths.validate(path) }
        let size = archive_entry_size_is_set(entry) != 0 ? archive_entry_size(entry) : nil
        guard size.map({ $0 >= 0 && $0 <= DocumentLimits.expandedBytes }) ?? true else { throw DocumentToolFailure(String(localized: "An archive entry has an invalid or excessive size.")) }
        guard !directory || size == nil || size == 0 else { throw DocumentToolFailure(String(localized: "An archive directory declares unexpected file data.")) }
        return ArchiveMember(path: path, isDirectory: directory, size: directory ? nil : size)
    }
    private func check(_ code: Int32, _ archive: OpaquePointer) throws { guard code == 0 else { throw failure(archive) } }
    private func failure(_ archive: OpaquePointer) -> DocumentToolFailure {
        DocumentToolFailure(String(localized: "Archive operation failed: ") + (archive_error_string(archive).map { String(cString: $0) } ?? String(localized: "unsupported or damaged archive")))
    }
}

private struct ArchivePaths {
    private var explicit: Set<String> = []
    private var nodes: [String: (directory: Bool, literal: Data)] = [:]
    static func validate(_ path: String) throws {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.utf8.count <= 4_096, !parts.isEmpty, parts.count <= 64,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 }),
              !path.contains("\\"), !path.contains(":"), path.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw DocumentToolFailure(String(localized: "An archive path is unsafe or too deep. Absolute paths, traversal and platform-ambiguous names are refused."))
        }
    }
    mutating func add(_ member: ArchiveMember) throws {
        try Self.validate(member.path)
        let parts = member.path.split(separator: "/").map(String.init)
        for index in parts.indices {
            let literal = parts[...index].joined(separator: "/")
            let path = literal.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            let directory = index < parts.count - 1 || member.isDirectory
            if let previous = nodes[path], !previous.directory || !directory || previous.literal != Data(literal.utf8) { throw DocumentToolFailure(String(localized: "The archive has conflicting file/folder paths or case/Unicode aliases.")) }
            if index == parts.count - 1, !explicit.insert(path).inserted { throw DocumentToolFailure(String(localized: "The archive has duplicate or case/Unicode-aliased names.")) }
            nodes[path] = (directory, Data(literal.utf8))
            guard nodes.count <= 20_000 else { throw DocumentToolFailure(String(localized: "The archive has too many implicit folders.")) }
        }
    }
}
