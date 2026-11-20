import Darwin
import Foundation

/// Apple's copyfile streams data/metadata and preserves symlinks without following
/// them. No clone flag: reported bytes come from COPYFILE_STATE_COPIED callbacks.
/// One instance belongs to one operation; no file-sized buffer or chunk history.
final class TransferCopyService {
    private let progress: TransferProgressHandler
    private let monitor: TransferMonitor
    private var total: Int64 = 0
    private var completed: Int64 = 0
    private var lastFile: String?
    private var lastCopied: Int64 = 0
    private var callbackFailure: Int32?

    init(progress: @escaping TransferProgressHandler, monitor: TransferMonitor) {
        self.progress = progress; self.monitor = monitor
    }

    func copy(_ source: URL, to destination: URL) throws {
        total = try byteCount(source)
        try checkCancellation()
        progress(TransferProgress(totalBytes: total, stage: .copying))
        guard let state = copyfile_state_alloc() else { throw POSIXError(.ENOMEM) }
        defer { copyfile_state_free(state) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: copyfile_callback_t = { what, stage, state, source, _, context in
            guard let context else { return COPYFILE_QUIT }
            return Unmanaged<TransferCopyService>.fromOpaque(context).takeUnretainedValue()
                .receive(what, stage, state, source)
        }
        guard copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), context) == 0,
              copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL)
        let result = copyfile(source.path, destination.path, state, flags)
        let code = errno
        try checkCancellation()
        if let callbackFailure { throw POSIXError(POSIXErrorCode(rawValue: callbackFailure) ?? .EIO) }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
        // A changed tree cannot honestly use its old planned total. Never fabricate
        // a final 100% by assigning completed = total.
        progress(TransferProgress(totalBytes: total, completedBytes: completed, stage: .committing))
    }

    private func receive(_ what: Int32, _ stage: Int32, _ state: copyfile_state_t?, _ source: UnsafePointer<CChar>?) -> Int32 {
        if monitor.isCancelled || Task.isCancelled { return COPYFILE_QUIT }
        if stage == COPYFILE_ERR || what == COPYFILE_RECURSE_ERROR {
            callbackFailure = errno == 0 ? EIO : errno
            return COPYFILE_QUIT
        }
        if what == COPYFILE_COPY_DATA, let state {
            let file = source.map { String(cString: $0) }
            if file != lastFile || stage == COPYFILE_START { lastFile = file; lastCopied = 0 }
            var bytes: off_t = 0
            if copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &bytes) == 0, bytes >= lastCopied {
                let delta = bytes - lastCopied
                if completed <= Int64.max - delta { completed += delta }
                lastCopied = bytes
                progress(TransferProgress(totalBytes: total, completedBytes: completed, stage: .copying))
            }
        }
        return COPYFILE_CONTINUE
    }

    private func byteCount(_ url: URL) throws -> Int64 {
        func size(_ item: URL) throws -> (Int64, Bool) {
            try checkCancellation()
            var entry = stat()
            guard lstat(item.path, &entry) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let kind = entry.st_mode & S_IFMT
            guard kind == S_IFREG || kind == S_IFDIR || kind == S_IFLNK else {
                throw BrowserFailure(title: String(localized: "Unsupported transfer item"), reason: String(localized: "Only regular files, folders and symbolic links can be copied."), url: item)
            }
            return (kind == S_IFREG ? max(0, entry.st_size) : 0, kind == S_IFDIR)
        }
        let (initial, directory) = try size(url)
        guard directory else { return initial }
        var enumerationError: (any Error)?
        guard let entries = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [], errorHandler: { _, error in enumerationError = error; return false }) else {
            throw CocoaError(.fileReadUnknown)
        }
        var count = initial
        while let item = entries.nextObject() as? URL {
            let (bytes, _) = try size(item)
            let (sum, overflow) = count.addingReportingOverflow(bytes)
            guard !overflow else { throw POSIXError(.EOVERFLOW) }
            count = sum
        }
        if let enumerationError { throw enumerationError }
        return count
    }
    private func checkCancellation() throws {
        if monitor.isCancelled { throw CancellationError() }
        try Task.checkCancellation()
    }
}
