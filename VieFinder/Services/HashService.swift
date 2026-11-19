import CryptoKit
import Darwin
import Foundation

protocol HashProviding: Sendable {
    func hash(_ url: URL, algorithm: HashAlgorithm,
              progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash
}

/// User-initiated, read-only streaming. Each invocation owns its descriptor and
/// digest. Memory is bounded by one 1 MiB chunk, independent of file size.
actor HashService: HashProviding {
    func hash(_ url: URL, algorithm: HashAlgorithm,
              progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        try Task.checkCancellation()
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let cloud = CloudFileState.read(try fresh.resourceValues(forKeys: CloudFileState.keys))
        guard cloud == nil || cloud == .availableLocally || cloud == .downloadedNeedsUpdate else {
            throw HashFailure.localCopyRequired
        }
        let initial = try stamp(url)
        // O_NONBLOCK avoids blocking on a substituted FIFO; O_NOFOLLOW refuses
        // a final-component symlink. Validate the opened entry before any read.
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { throw posixError() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        guard try stamp(descriptor) == initial else { throw HashFailure.changedDuringRead }
        switch algorithm {
        case .sha256: return try await stream(SHA256(), handle: handle, url: url, initial: initial, algorithm: algorithm, progress: progress)
        case .sha512: return try await stream(SHA512(), handle: handle, url: url, initial: initial, algorithm: algorithm, progress: progress)
        case .md5: return try await stream(Insecure.MD5(), handle: handle, url: url, initial: initial, algorithm: algorithm, progress: progress)
        }
    }

    private func stream<H: HashFunction>(_ digest: H, handle: FileHandle, url: URL, initial: Stamp,
                                       algorithm: HashAlgorithm,
                                       progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        var digest = digest
        var completed: Int64 = 0
        let clock = ContinuousClock()
        var lastUpdate = clock.now
        await progress(HashProgress(completedBytes: 0, totalBytes: initial.size))
        while true {
            try Task.checkCancellation()
            let data = try autoreleasepool { try handle.read(upToCount: 1_048_576) ?? Data() }
            if data.isEmpty { break }
            // Detect growth early, including an indefinitely appended source.
            guard Int64(data.count) <= initial.size - completed else { throw HashFailure.changedDuringRead }
            digest.update(data: data)
            completed += Int64(data.count)
            if lastUpdate.duration(to: clock.now) >= .milliseconds(100) {
                guard try stamp(handle.fileDescriptor) == initial else { throw HashFailure.changedDuringRead }
                await progress(HashProgress(completedBytes: completed, totalBytes: initial.size))
                lastUpdate = clock.now
            }
        }
        try Task.checkCancellation()
        guard completed == initial.size, try stamp(handle.fileDescriptor) == initial,
              try stamp(url) == initial else { throw HashFailure.changedDuringRead }
        let hex = digest.finalize().map { String(format: "%02x", $0) }.joined()
        await progress(HashProgress(completedBytes: completed, totalBytes: initial.size))
        try Task.checkCancellation()
        guard try stamp(handle.fileDescriptor) == initial, try stamp(url) == initial else { throw HashFailure.changedDuringRead }
        return FileHash(algorithm: algorithm, hex: hex, byteCount: completed, calculatedAt: Date())
    }

    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: Int64
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int
        init(_ value: stat) throws {
            guard value.st_mode & S_IFMT == S_IFREG, value.st_size >= 0 else { throw HashFailure.regularFileRequired }
            device = value.st_dev; inode = value.st_ino; size = value.st_size
            modifiedSeconds = value.st_mtimespec.tv_sec; modifiedNanoseconds = value.st_mtimespec.tv_nsec
            changedSeconds = value.st_ctimespec.tv_sec; changedNanoseconds = value.st_ctimespec.tv_nsec
        }
    }

    private func stamp(_ url: URL) throws -> Stamp {
        var value = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in path.map { lstat($0, &value) } ?? -1 }
        guard status == 0 else { throw posixError() }
        return try Stamp(value)
    }

    private func stamp(_ descriptor: Int32) throws -> Stamp {
        var value = stat()
        guard fstat(descriptor, &value) == 0 else { throw posixError() }
        return try Stamp(value)
    }

    private func posixError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
