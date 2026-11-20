import Darwin
import Foundation

struct CopyVerificationFailure: LocalizedError, Sendable {
    let committed: FileOperationResult
    let detail: String
    var errorDescription: String? { detail }
}

/// Opt-in regular-file verification around the existing guarded copy pipeline.
/// It does not change staging/commit/Replace, verify trees, or handle Evidence copies.
actor CopyVerificationService: FileOperationsProviding {
    private let base: any FileOperationsProviding
    private let hashes: any HashProviding
    private let algorithm: HashAlgorithm

    init(base: any FileOperationsProviding, algorithm: HashAlgorithm, hashes: any HashProviding = HashService()) {
        self.base = base; self.algorithm = algorithm; self.hashes = hashes
    }

    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        try await perform(operation, choice: choice, expected: expected, progress: { _ in })
    }

    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult {
        let source: URL
        switch operation {
        case let .copy(url, _), let .duplicate(url): source = url
        default: return try await base.perform(operation, choice: choice, expected: expected, progress: progress)
        }
        try Task.checkCancellation()
        let original = try entry(source)
        var fresh = source; fresh.removeAllCachedResourceValues()
        guard original.1, (try fresh.resourceValues(forKeys: [.isPackageKey])).isPackage != true else {
            return try await base.perform(operation, choice: choice, expected: expected, progress: progress)
        }
        progress(TransferProgress(stage: .preparing))
        let sourceHash = try await hashes.hash(source, algorithm: algorithm, progress: { _ in })
        try validate(sourceHash, size: original.0.size)
        guard try entry(source).0 == original.0 else { throw HashFailure.changedDuringRead }
        try Task.checkCancellation()
        let copyProgress = TransferMonitor()
        let result = try await base.perform(operation, choice: choice, expected: expected, progress: { value in
            copyProgress.update(value); progress(value)
        })
        guard case let .completed(destination, _) = result else { return result }
        // A committed copy is retained on every later failure or cancellation.
        do {
            guard let destination else { throw EvidenceError.missingDestination }
            var verifying = copyProgress.snapshot(); verifying.stage = .verifying
            progress(verifying)
            try Task.checkCancellation()
            guard try entry(source).0 == original.0 else { throw HashFailure.changedDuringRead }
            let copied = try entry(destination)
            guard copied.1 else { throw HashFailure.regularFileRequired }
            let destinationHash = try await hashes.hash(destination, algorithm: algorithm, progress: { _ in })
            try validate(destinationHash, size: copied.0.size)
            try Task.checkCancellation()
            guard try entry(source).0 == original.0, try entry(destination).0 == copied.0 else { throw HashFailure.changedDuringRead }
            guard sourceHash.byteCount == destinationHash.byteCount,
                  sourceHash.hex.lowercased() == destinationHash.hex.lowercased() else {
                throw BrowserFailure(title: String(localized: "Copy hash mismatch"), reason: String(localized: "Source and destination data-fork hashes differ."), url: destination)
            }
            return result
        } catch {
            let failure = BrowserFailure(title: String(localized: "Copy committed; verification incomplete"),
                reason: String(localized: "The destination is retained and is not verified. Inspect it before Retry. ") + (error is CancellationError ? String(localized: "Verification was cancelled.") : error.localizedDescription),
                url: destination)
            throw CopyVerificationFailure(committed: result, detail: failure.localizedDescription)
        }
    }

    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction {
        try await base.dropAction(for: sources, to: destination, forceCopy: forceCopy)
    }

    private func validate(_ hash: FileHash, size: Int64) throws {
        let length = switch algorithm { case .sha256: 64; case .sha512: 128; case .md5: 32 }
        guard hash.algorithm == algorithm, hash.byteCount == size, hash.hex.utf8.count == length,
              hash.hex.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else {
            throw EvidenceError.invalidHash
        }
    }

    private func entry(_ url: URL) throws -> (FileEntryStamp, Bool) {
        var value = stat()
        guard url.isFileURL, lstat(url.path, &value) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return (FileEntryStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
            modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
            changedSeconds: value.st_ctimespec.tv_sec, changedNanoseconds: value.st_ctimespec.tv_nsec), value.st_mode & S_IFMT == S_IFREG)
    }
}
