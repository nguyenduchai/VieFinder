import Darwin
import Foundation

protocol EvidenceCopyProviding: Sendable {
    func copy(_ source: URL, to directory: URL, version: String,
              conflict: @escaping @Sendable (FileConflict) async -> ConflictDecision,
              progress: @escaping @Sendable (VerificationStage, HashProgress?) async -> Void) async -> VerificationRecord
}

/// An explicit sequential copy/verification command. There is no scheduler or queue.
actor EvidenceCopyService: EvidenceCopyProviding {
    private let operations: any FileOperationsProviding
    private let hashes: any HashProviding
    init(operations: any FileOperationsProviding, hashes: any HashProviding = HashService()) {
        self.operations = operations; self.hashes = hashes
    }

    func copy(_ source: URL, to directory: URL, version: String,
              conflict: @escaping @Sendable (FileConflict) async -> ConflictDecision,
              progress: @escaping @Sendable (VerificationStage, HashProgress?) async -> Void) async -> VerificationRecord {
        var record = VerificationRecord(source: source, destination: directory.appendingPathComponent(source.lastPathComponent), applicationVersion: version)
        do {
            try Task.checkCancellation()
            let original = try stamp(source)
            record.size = original.size
            var fresh = source; fresh.removeAllCachedResourceValues()
            let values = try fresh.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .isPackageKey])
            guard values.isPackage != true else { throw EvidenceError.regularFilesOnly }
            record.creationDate = values.creationDate; record.modificationDate = values.contentModificationDate
            await progress(.source, nil)
            let sourceHash = try await hashes.hash(source, algorithm: .sha256) { await progress(.source, $0) }
            try validate(sourceHash, size: original.size)
            record.sourceHash = sourceHash.hex.lowercased()
            guard try stamp(source) == original else { throw EvidenceError.changedSource }
            try Task.checkCancellation()
            await progress(.copy, nil)
            let operation = FileOperation.copy(source, to: directory)
            var result = try await operations.perform(operation, choice: nil, expected: nil)
            while case let .conflict(item) = result {
                let decision = await conflict(item)
                try Task.checkCancellation()
                if decision.choice == .cancel { throw CancellationError() }
                guard try stamp(source) == original else { throw EvidenceError.changedSource }
                result = try await operations.perform(operation, choice: decision.choice, expected: item.stamp)
            }
            switch result {
            case let .completed(destination, _):
                // Record commit before any cancellable verification step.
                record.copyCommitted = true
                guard let destination else { throw EvidenceError.missingDestination }
                record.destination = destination
            case .skipped:
                record.status = .skipped; record.detail = String(localized: "No copy was committed."); record.verifiedAt = Date(); return record
            case .conflict: throw EvidenceError.missingDestination
            }
            try Task.checkCancellation()
            guard try stamp(source) == original else { throw EvidenceError.changedSource }
            let destinationStamp = try stamp(record.destination)
            await progress(.destination, nil)
            let destinationHash = try await hashes.hash(record.destination, algorithm: .sha256) { await progress(.destination, $0) }
            try validate(destinationHash, size: destinationStamp.size)
            record.destinationHash = destinationHash.hex.lowercased()
            try Task.checkCancellation()
            guard try stamp(source) == original, try stamp(record.destination) == destinationStamp else { throw EvidenceError.changedSource }
            if sourceHash.byteCount == destinationHash.byteCount && record.sourceHash == record.destinationHash {
                record.status = .verified
                record.detail = String(localized: "Source and destination hashes are identical.")
            } else {
                record.detail = String(localized: "SHA-256 or byte count differs. The committed destination has been retained for review.")
            }
        } catch is CancellationError {
            record.status = .cancelled
            record.detail = record.copyCommitted ? String(localized: "Verification cancelled. The committed destination is retained and is not verified.") : String(localized: "Cancelled before a copy was committed.")
        } catch {
            record.detail = error.localizedDescription + (record.copyCommitted ? String(localized: " The committed destination is retained and is not verified.") : String(localized: " No verified copy was produced."))
        }
        record.verifiedAt = Date()
        return record
    }

    private func validate(_ hash: FileHash, size: Int64) throws {
        guard hash.algorithm == .sha256, hash.byteCount == size, hash.hex.utf8.count == 64,
              hash.hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) || (65...70).contains($0) }) else { throw EvidenceError.invalidHash }
    }

    private func stamp(_ url: URL) throws -> FileEntryStamp {
        guard url.isFileURL else { throw EvidenceError.regularFilesOnly }
        var value = stat()
        guard lstat(url.path, &value) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard value.st_mode & S_IFMT == S_IFREG else { throw EvidenceError.regularFilesOnly }
        return FileEntryStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
            modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
            changedSeconds: value.st_ctimespec.tv_sec, changedNanoseconds: value.st_ctimespec.tv_nsec)
    }
}
