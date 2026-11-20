import Darwin
import Foundation

/// Owned, read-only regular descriptor. Parsing stays on the calling service actor.
final class DocumentReadFile {
    let fd: Int32
    let input: DocumentInput
    private let parent: Int32
    private let parentDevice: dev_t
    private let parentInode: ino_t
    init(_ url: URL, maximum: Int64, expected: DocumentInput? = nil) throws {
        guard Self.validInputURL(url) else { throw DocumentToolFailure(String(localized: "Choose an absolute regular local file.")) }
        try Self.local(url)
        let p = Darwin.open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        // A native Open panel can grant only the file. Do not demand broader
        // directory access: use a pinned file descriptor and path stamp checks.
        if p < 0, errno != EACCES && errno != EPERM { throw Self.posix() }
        var ps = stat(), before = stat()
        if p >= 0 {
            do { try Self.local(url.deletingLastPathComponent()) }
            catch { Darwin.close(p); throw error }
        }
        let status = p >= 0 ? fstat(p, &ps) : 0
        let entryStatus = p >= 0 ? fstatat(p, url.lastPathComponent, &before, AT_SYMLINK_NOFOLLOW) : lstat(url.path, &before)
        guard status == 0, entryStatus == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_size >= 0, before.st_size <= maximum else {
            if p >= 0 { Darwin.close(p) }
            throw DocumentToolFailure(String(localized: "The input is not a regular file, is a link, or exceeds the tool's size limit."))
        }
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        let f = p >= 0 ? openat(p, url.lastPathComponent, flags) : Darwin.open(url.path, flags)
        guard f >= 0 else { if p >= 0 { Darwin.close(p) }; throw Self.posix() }
        fd = f; parent = p; parentDevice = ps.st_dev; parentInode = ps.st_ino
        input = DocumentInput(url: url, stamp: Self.stamp(before))
        if let expected, expected != input { throw DocumentToolFailure(String(localized: "A source changed. Load or browse it again.")) }
        try verify()
    }
    deinit { Darwin.close(fd); if parent >= 0 { Darwin.close(parent) } }
    func verify() throws {
        var a = stat(), b = stat(), p = stat()
        let entryStatus = parent >= 0 ? fstatat(parent, input.url.lastPathComponent, &b, AT_SYMLINK_NOFOLLOW) : lstat(input.url.path, &b)
        guard fstat(fd, &a) == 0, entryStatus == 0,
              a.st_mode & S_IFMT == S_IFREG, b.st_mode & S_IFMT == S_IFREG,
              Self.stamp(a) == input.stamp, Self.stamp(b) == input.stamp else {
            throw DocumentToolFailure(String(localized: "A source changed or disconnected. No result was committed."))
        }
        if parent >= 0 {
            guard lstat(input.url.deletingLastPathComponent().path, &p) == 0, p.st_mode & S_IFMT == S_IFDIR,
                  p.st_dev == parentDevice, p.st_ino == parentInode else {
                throw DocumentToolFailure(String(localized: "A source parent changed or disconnected. No result was committed."))
            }
        }
    }
    func data() throws -> Data {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 1_048_576)
        while data.count < input.stamp.size {
            try Task.checkCancellation(); try verify()
            let n = pread(fd, &buffer, min(buffer.count, Int(input.stamp.size) - data.count), off_t(data.count))
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { throw DocumentToolFailure(String(localized: "The source could not be read completely.")) }
            data.append(contentsOf: buffer.prefix(n))
        }
        try verify(); return data
    }
    static func validInputURL(_ url: URL) -> Bool {
        // NSOpenPanel may return /private/tmp while Foundation standardizes it
        // to /tmp. Keep the granted URL and descriptor checks; URL equality
        // with standardizedFileURL would reject this valid system alias.
        url.isFileURL && url.path.hasPrefix("/") &&
            !url.pathComponents.contains { $0 == "." || $0 == ".." }
    }
    static func local(_ url: URL) throws {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let v = try fresh.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey, .ubiquitousItemIsUploadingKey])
        guard v.isUbiquitousItem != true || ((v.ubiquitousItemDownloadingStatus == .current || v.ubiquitousItemDownloadingStatus == .downloaded) && v.ubiquitousItemIsDownloading != true && v.ubiquitousItemIsUploading != true) else {
            throw DocumentToolFailure(String(localized: "This input needs a confirmed local copy. Use the existing download workflow before retrying."))
        }
    }
    static func stamp(_ s: stat) -> OCRFingerprint {
        OCRFingerprint(device: s.st_dev, inode: s.st_ino, size: s.st_size, modifiedSeconds: s.st_mtimespec.tv_sec,
            modifiedNanoseconds: s.st_mtimespec.tv_nsec, changedSeconds: s.st_ctimespec.tv_sec, changedNanoseconds: s.st_ctimespec.tv_nsec)
    }
    static func posix() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

/// Creates only a new derivative. A complete file/tree is committed with EXCL.
/// Cleanup is limited to this invocation's mode-0700, identity-checked staging directory.
final class DocumentOutput {
    let url: URL
    let stage: URL
    let payload: URL
    private let parent: Int32
    private let directory: Int32
    private let parentStamp: stat
    private let stageStamp: stat
    init(directory url: URL, name: String, isDirectory: Bool) throws {
        try Self.name(name)
        let p = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard p >= 0 else { throw DocumentReadFile.posix() }
        var ps = stat(), occupied = stat()
        guard fstat(p, &ps) == 0 else { Darwin.close(p); throw DocumentReadFile.posix() }
        guard fstatat(p, name, &occupied, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT else {
            Darwin.close(p); throw DocumentToolFailure(String(localized: "The output name already exists or is unavailable. Choose a new name; existing items are kept."))
        }
        let stageName = ".VieFinder-Document-" + UUID().uuidString
        guard mkdirat(p, stageName, 0o700) == 0 else { Darwin.close(p); throw DocumentReadFile.posix() }
        let d = openat(p, stageName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var ds = stat()
        guard d >= 0, fstat(d, &ds) == 0 else { if d >= 0 { Darwin.close(d) }; unlinkat(p, stageName, AT_REMOVEDIR); Darwin.close(p); throw DocumentReadFile.posix() }
        parent = p; directory = d; parentStamp = ps; stageStamp = ds
        self.url = url.appendingPathComponent(name); stage = url.appendingPathComponent(stageName); payload = stage.appendingPathComponent("output")
        if isDirectory, mkdirat(d, "output", 0o700) != 0 { throw DocumentReadFile.posix() }
    }
    deinit {
        var current = stat()
        if lstat(stage.path, &current) == 0, current.st_mode & S_IFMT == S_IFDIR,
           current.st_dev == stageStamp.st_dev, current.st_ino == stageStamp.st_ino { try? FileManager.default.removeItem(at: stage) }
        Darwin.close(directory); Darwin.close(parent)
    }
    func createFile(_ relative: String = "output") throws -> Int32 {
        let fd = openat(directory, relative, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw DocumentReadFile.posix() }; return fd
    }
    func write(_ data: Data, relative: String = "output") throws {
        let fd = try createFile(relative); defer { Darwin.close(fd) }
        try Self.write(data, to: fd)
        guard fsync(fd) == 0 else { throw DocumentReadFile.posix() }
    }
    static func write(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                try Task.checkCancellation()
                let n = Darwin.write(fd, raw.baseAddress?.advanced(by: offset), raw.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw DocumentReadFile.posix() }; offset += n
            }
        }
    }
    func commit() throws -> URL {
        try Task.checkCancellation()
        var p = stat(), s = stat()
        guard lstat(url.deletingLastPathComponent().path, &p) == 0, p.st_mode & S_IFMT == S_IFDIR,
              p.st_dev == parentStamp.st_dev, p.st_ino == parentStamp.st_ino,
              fstatat(parent, stage.lastPathComponent, &s, AT_SYMLINK_NOFOLLOW) == 0,
              s.st_mode & S_IFMT == S_IFDIR, s.st_dev == stageStamp.st_dev, s.st_ino == stageStamp.st_ino else {
            throw DocumentToolFailure(String(localized: "The output directory changed. No derivative was committed."))
        }
        guard renameatx_np(directory, "output", parent, url.lastPathComponent, UInt32(RENAME_EXCL)) == 0 else { throw DocumentReadFile.posix() }
        return url
    }
    static func name(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", name.utf8.count <= 240,
              name.rangeOfCharacter(from: .controlCharacters) == nil, !name.contains("/"), !name.contains("\\"), !name.contains(":") else {
            throw DocumentToolFailure(String(localized: "Use a new output name of 1–240 UTF-8 bytes without slashes, colons or control characters."))
        }
    }
}
