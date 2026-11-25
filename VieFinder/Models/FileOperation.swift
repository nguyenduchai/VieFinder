import Foundation

enum FileOperation: Sendable {
    case copy(URL, to: URL)
    case move(URL, to: URL)
    case rename(URL, name: String)
    case duplicate(URL)
    case newFolder(URL, name: String)
    case trash(URL)

    var source: URL? {
        switch self {
        case let .copy(url, _), let .move(url, _), let .rename(url, _),
             let .duplicate(url), let .trash(url): url
        case .newFolder: nil
        }
    }

    /// Name shown in the Activity Log for a skipped item.
    var displayName: String? {
        if case let .newFolder(_, name) = self { return name }
        return source?.lastPathComponent
    }

    var removesSource: Bool {
        switch self { case .move, .rename, .trash: true; default: false }
    }
}

enum ConflictChoice: String, CaseIterable, Sendable {
    case replace = "Replace", keepBoth = "Keep Both", skip = "Skip", cancel = "Cancel"
}

/// Identifies the entry that the user actually agreed to replace (including symlinks).
struct FileEntryStamp: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int
    let modifiedNanoseconds: Int
    let changedSeconds: Int
    let changedNanoseconds: Int
}

struct FileConflict: Identifiable, Sendable {
    let id = UUID()
    let destination: URL
    let stamp: FileEntryStamp
    let canReplace: Bool
}

struct ConflictDecision: Sendable {
    let choice: ConflictChoice
    let applyToAll: Bool
}

enum FileOperationResult: Sendable {
    case completed(destination: URL?, replacedItemInTrash: URL?)
    case conflict(FileConflict)
    case skipped
}

enum DropAction: String, Sendable {
    case copy = "Copy", move = "Move"

    static func suggested(sourceVolumes: [String?], destinationVolume: String?, forceCopy: Bool) -> Self {
        guard !forceCopy, let destinationVolume, !sourceVolumes.isEmpty,
              sourceVolumes.allSatisfy({ $0 == destinationVolume }) else { return .copy }
        return .move
    }
}

protocol FileOperationsProviding: Sendable {
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction
}

// Existing injected providers remain compatible and explicitly indeterminate.
extension FileOperationsProviding {
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult {
        try await perform(operation, choice: choice, expected: expected)
    }
}
