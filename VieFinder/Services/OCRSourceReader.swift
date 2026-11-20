import CoreGraphics
import Darwin
import Foundation

/// Owns anchored read-only descriptors. Core Graphics requests bounded ranges;
/// no callback exposes or allocates an entire source file.
final class OCRSourceReader {
    let source: OCRSource
    private let descriptor: Int32
    private let parent: Int32
    private let lock = NSLock()
    private var readFailed = false

    init(_ url: URL, expected: OCRSource? = nil,
         availability: (URL) throws -> CloudFileState? = OCRSourceReader.cloudState) throws {
        try Task.checkCancellation()
        guard url.isFileURL, url.path.hasPrefix("/"), !url.lastPathComponent.isEmpty else { throw OCRFailure(String(localized: "Choose a regular local document.")) }
        let url = url.standardizedFileURL
        for location in [url.deletingLastPathComponent(), url] {
            let state = try availability(location)
            guard state == nil || state == .availableLocally || state == .downloadedNeedsUpdate else {
                throw OCRFailure(String(localized: "OCR requires a confirmed local copy. Use the browser's explicit availability/download workflow first."))
            }
        }
        let parent = Darwin.open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw Self.posix() }
        do {
            var folder = stat(), entry = stat()
            guard fstat(parent, &folder) == 0, fstatat(parent, url.lastPathComponent, &entry, AT_SYMLINK_NOFOLLOW) == 0 else { throw Self.posix() }
            guard entry.st_mode & S_IFMT == S_IFREG, entry.st_size >= 0 else { throw OCRFailure(String(localized: "OCR does not follow symbolic links or read folders/special files.")) }
            guard entry.st_size <= OCRLimits.inputBytes else { throw OCRFailure(String(localized: "This document exceeds the 512 MiB OCR input limit. Choose a smaller document.")) }
            let source = OCRSource(url: url, parentDevice: folder.st_dev, parentInode: folder.st_ino, fingerprint: Self.fingerprint(entry))
            guard expected == nil || expected == source else { throw OCRFailure(String(localized: "The indexed source changed or moved. OCR it again before using its text.")) }
            let fd = openat(parent, url.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw Self.posix() }
            var opened = stat()
            guard fstat(fd, &opened) == 0, opened.st_mode & S_IFMT == S_IFREG, Self.fingerprint(opened) == source.fingerprint else {
                close(fd); throw OCRFailure(String(localized: "The document changed while it was opened."))
            }
            self.parent = parent; descriptor = fd; self.source = source
        } catch { close(parent); throw error }
    }
    deinit { close(descriptor); close(parent) }

    static func cloudState(_ url: URL) throws -> CloudFileState? {
        var fresh = url; fresh.removeAllCachedResourceValues()
        return CloudFileState.read(try fresh.resourceValues(forKeys: CloudFileState.keys))
    }
    func verify() throws {
        var file = stat(), entry = stat(), folder = stat()
        guard fstat(descriptor, &file) == 0,
              fstatat(parent, source.url.lastPathComponent, &entry, AT_SYMLINK_NOFOLLOW) == 0,
              lstat(source.url.deletingLastPathComponent().path, &folder) == 0,
              folder.st_mode & S_IFMT == S_IFDIR, folder.st_dev == source.parentDevice, folder.st_ino == source.parentInode,
              file.st_mode & S_IFMT == S_IFREG, entry.st_mode & S_IFMT == S_IFREG,
              Self.fingerprint(file) == source.fingerprint, Self.fingerprint(entry) == source.fingerprint,
              !hasReadFailure else { throw OCRFailure(String(localized: "The document changed or became unavailable. No partial document index was saved; OCR it again.")) }
    }
    func provider() throws -> CGDataProvider {
        let retained = Unmanaged.passRetained(self)
        var callbacks = CGDataProviderDirectCallbacks(version: 0, getBytePointer: nil, releaseBytePointer: nil,
            getBytesAtPosition: { info, buffer, position, count in
                guard let info else { return 0 }
                return Unmanaged<OCRSourceReader>.fromOpaque(info).takeUnretainedValue().read(buffer, position: position, count: count)
            }, releaseInfo: { info in
                if let info { Unmanaged<OCRSourceReader>.fromOpaque(info).release() }
            })
        guard let provider = CGDataProvider(directInfo: retained.toOpaque(), size: source.fingerprint.size, callbacks: &callbacks) else {
            retained.release(); throw OCRFailure(String(localized: "Unable to create a read-only document provider."))
        }
        return provider
    }
    private var hasReadFailure: Bool { lock.lock(); defer { lock.unlock() }; return readFailed }
    private func failRead() { lock.lock(); readFailed = true; lock.unlock() }
    private func read(_ buffer: UnsafeMutableRawPointer, position: Int64, count: Int) -> Int {
        do { try verify() } catch { failRead(); return 0 }
        guard position >= 0, position < source.fingerprint.size, count > 0 else { return 0 }
        let length = min(count, Int(source.fingerprint.size - position))
        var completed = 0
        while completed < length {
            let amount = pread(descriptor, buffer.advanced(by: completed), min(length - completed, 1_048_576), position + Int64(completed))
            if amount < 0 && errno == EINTR { continue }
            guard amount > 0 else { failRead(); return 0 }
            completed += amount
        }
        do { try verify() } catch { failRead(); return 0 }
        return completed
    }
    private static func fingerprint(_ s: stat) -> OCRFingerprint {
        OCRFingerprint(device: s.st_dev, inode: s.st_ino, size: s.st_size,
            modifiedSeconds: s.st_mtimespec.tv_sec, modifiedNanoseconds: s.st_mtimespec.tv_nsec,
            changedSeconds: s.st_ctimespec.tv_sec, changedNanoseconds: s.st_ctimespec.tv_nsec)
    }
    private static func posix() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
