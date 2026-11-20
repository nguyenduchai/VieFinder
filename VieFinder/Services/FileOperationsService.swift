import Darwin
import Foundation

/// All filesystem work, including validation and copies, stays off MainActor.
/// Each request owns an isolated worker; admission/path exclusion belongs to the caller.
actor FileOperationsService: FileOperationsProviding {
    typealias TrashHandler = @Sendable (URL) throws -> URL
    private let manager = FileManager()
    typealias MutationAuthorizer = @Sendable (FileOperation, URL?) async throws -> Void
    private let authorize: MutationAuthorizer
    private let trash: TrashHandler

    init(trash: @escaping TrashHandler = { url in
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        guard let result else {
            throw BrowserFailure(title: String(localized: "Trash location unavailable"), reason: String(localized: "The system did not return the trashed item's location."), url: url)
        }
        return result as URL
    }, authorize: @escaping MutationAuthorizer = { _, _ in }) { self.trash = trash; self.authorize = authorize }

    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction {
        try validateDirectory(destination)
        let destinationVolume = try stamp(destination).map { String($0.device) }
        let volumes = try sources.map { try stamp($0).map { String($0.device) } }
        return DropAction.suggested(sourceVolumes: volumes, destinationVolume: destinationVolume, forceCopy: forceCopy)
    }

    func perform(_ operation: FileOperation, choice: ConflictChoice? = nil, expected: FileEntryStamp? = nil) async throws -> FileOperationResult {
        try await execute(operation, choice: choice, expected: expected, progress: nil)
    }

    // Separate workers allow the queue's bounded independent requests to stream concurrently.
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult {
        let worker = FileOperationsService(trash: trash, authorize: authorize)
        return try await worker.execute(operation, choice: choice, expected: expected, progress: progress)
    }

    private func execute(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: TransferProgressHandler?) async throws -> FileOperationResult {
        try Task.checkCancellation()
        if choice == .cancel || choice == .skip { return .skipped }
        try await authorize(operation, nil)
        let source = operation.source?.standardizedFileURL
        if let source {
            guard source.isFileURL, source.path != "/" else { throw failure(String(localized: "Select an item inside a folder."), at: source) }
            guard try stamp(source) != nil else { throw failure(String(localized: "The source no longer exists."), at: source) }
        }
        if case .trash = operation, let source {
            return .completed(destination: try trash(source), replacedItemInTrash: nil)
        }

        var destination: URL
        var unique = false
        switch operation {
        case let .copy(url, directory), let .move(url, directory):
            try validateDirectory(directory)
            destination = directory.appendingPathComponent(url.lastPathComponent)
        case let .rename(url, name):
            try FilenameConflictResolver.validate(name)
            destination = url.deletingLastPathComponent().appendingPathComponent(name)
        case let .duplicate(url): destination = url; unique = true
        case let .newFolder(directory, name):
            try FilenameConflictResolver.validate(name)
            try validateDirectory(directory)
            destination = directory.appendingPathComponent(name)
        case .trash: throw failure(String(localized: "Select an item to move to Trash."), at: source)
        }
        destination = destination.standardizedFileURL
        try validateDirectory(destination.deletingLastPathComponent())
        if let source {
            if source == destination && operation.removesSource {
                return .completed(destination: destination, replacedItemInTrash: nil)
            }
            let attributes = try manager.attributesOfItem(atPath: source.path)
            if attributes[.type] as? FileAttributeType == .typeDirectory {
                let origin = source.resolvingSymlinksInPath().pathComponents
                let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
                guard !parent.starts(with: origin) else { throw failure(String(localized: "A folder cannot be placed inside itself."), at: destination) }
            }
        }
        if unique || choice == .keepBoth { destination = try uniqueDestination(destination) }
        var existing = try stamp(destination)
        let sourceStamp = try source.flatMap { try stamp($0) }
        let sameEntry = existing != nil && existing?.device == sourceStamp?.device && existing?.inode == sourceStamp?.inode
        // Case-only renames refer to the same entry on case-insensitive volumes.
        let caseRename: Bool
        if case .rename = operation, let source {
            caseRename = sameEntry && source.deletingLastPathComponent() == destination.deletingLastPathComponent()
                && source.lastPathComponent.caseInsensitiveCompare(destination.lastPathComponent) == .orderedSame
        } else { caseRename = false }
        if let existing, !caseRename {
            if choice != .replace || expected != existing || sameEntry {
                return .conflict(FileConflict(destination: destination, stamp: existing, canReplace: !sameEntry))
            }
        }
        if caseRename { existing = nil }

        try await authorize(operation, destination)

        // Stage in the destination filesystem. EXCL prevents a race from overwriting
        // a newly created name; SWAP preserves an explicitly replaced entry.
        let stage = destination.deletingLastPathComponent().appendingPathComponent(".casefinder-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        // Preserve the destination's real name when a swapped-out item reaches
        // Trash, so the retained previous version is recognizable there.
        let payload = stage.appendingPathComponent(destination.lastPathComponent)
        var ownsOriginal = false
        var copiedMove = false
        let monitor = TransferMonitor()
        func prepareCopy(_ source: URL) async throws {
            if let progress {
                try await withTaskCancellationHandler {
                    try TransferCopyService(progress: progress, monitor: monitor).copy(source, to: payload)
                } onCancel: { monitor.cancel() }
            } else { try manager.copyItem(at: source, to: payload) }
        }
        func finishCopiedMove() throws {
            guard copiedMove, let source else { return }
            guard try stamp(source) == sourceStamp else {
                throw failure(String(localized: "The copy was committed at \(destination.path), but the source changed and was retained. Inspect both before retrying."), at: source)
            }
            do { try manager.removeItem(at: source) }
            catch { throw failure(String(localized: "The copy was committed at \(destination.path), but the source could not be removed and was retained. Inspect both before retrying. \(error.localizedDescription)"), at: source) }
        }
        var preserveStage = false
        defer { if !preserveStage { try? manager.removeItem(at: stage) } }
        do {
            switch operation {
            case .newFolder: try manager.createDirectory(at: payload, withIntermediateDirectories: false)
            case .move, .rename:
                if let source {
                    if progress != nil, sourceStamp?.device != (try stamp(stage))?.device {
                        // Copy first; cancellation/failure before commit leaves the source untouched.
                        try await prepareCopy(source)
                        copiedMove = true
                    } else {
                        ownsOriginal = true
                        try manager.moveItem(at: source, to: payload)
                    }
                }
            case .copy, .duplicate:
                if let source { try await prepareCopy(source) }
            case .trash: break
            }
            try Task.checkCancellation()
            try await authorize(operation, destination)
            if let existing {
                guard try stamp(destination) == existing else { throw failure(String(localized: "The destination changed while preparing this operation. Try again to review the new item."), at: destination) }
                try rename(payload, to: destination, flags: UInt32(RENAME_SWAP))
                let oldItem: URL
                do {
                    oldItem = try trash(payload)
                } catch {
                    // Put both entries back before reporting a failed replacement.
                    do { try rename(payload, to: destination, flags: UInt32(RENAME_SWAP)) }
                    catch {
                        preserveStage = true
                        throw failure(String(localized: "Replacement could not be rolled back. Both items are retained. Inspect \(destination.path) and recovery folder \(stage.path)."), at: destination)
                    }
                    throw error
                }
                ownsOriginal = false
                preserveStage = true // destination is committed; never roll it back on source-cleanup failure.
                defer { try? manager.removeItem(at: stage) }
                try finishCopiedMove()
                return .completed(destination: destination, replacedItemInTrash: oldItem)
            }
            try rename(payload, to: destination, flags: UInt32(RENAME_EXCL))
            ownsOriginal = false
            try finishCopiedMove()
            return .completed(destination: destination, replacedItemInTrash: nil)
        } catch {
            if ownsOriginal, !preserveStage, let source, try stamp(payload) != nil {
                // Never remove a moved original as temporary-file cleanup.
                do {
                    guard try stamp(source) == nil else { throw failure(String(localized: "The original name is occupied."), at: source) }
                    try manager.moveItem(at: payload, to: source)
                } catch {
                    preserveStage = true
                    throw failure(String(localized: "The move failed. Data is retained at \(payload.path); the original location is \(source.path). Recover this item before retrying. \(error.localizedDescription)"), at: payload)
                }
            }
            throw error
        }
    }

    private func validateDirectory(_ url: URL) throws {
        guard url.isFileURL else { throw failure(String(localized: "Choose a local folder."), at: url) }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        guard values.isDirectory == true, values.isSymbolicLink != true, values.isPackage != true else {
            throw failure(String(localized: "Choose a regular folder as the destination."), at: url)
        }
    }

    private func uniqueDestination(_ url: URL) throws -> URL {
        let metadata = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        var number = 1
        while true {
            try Task.checkCancellation()
            let name = FilenameConflictResolver.copyName(for: url, isDirectory: metadata?.isDirectory == true,
                                                         isPackage: metadata?.isPackage == true, number: number)
            let candidate = url.deletingLastPathComponent().appendingPathComponent(name)
            if try stamp(candidate) == nil { return candidate }
            number += 1
        }
    }

    private func stamp(_ url: URL) throws -> FileEntryStamp? {
        var value = stat()
        if lstat(url.path, &value) != 0 {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return FileEntryStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
                              modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
                              changedSeconds: value.st_ctimespec.tv_sec, changedNanoseconds: value.st_ctimespec.tv_nsec)
    }

    private func rename(_ source: URL, to destination: URL, flags: UInt32) throws {
        guard renamex_np(source.path, destination.path, flags) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func failure(_ reason: String, at url: URL?) -> BrowserFailure {
        BrowserFailure(title: String(localized: "Unable to complete file operation"), reason: reason, url: url)
    }
}
