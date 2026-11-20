import Foundation

enum FolderCompareStatus: String, CaseIterable, Identifiable, Sendable {
    case same = "Same", different = "Different", onlyLeft = "Only Left", onlyRight = "Only Right", unavailable = "Unavailable"
    var id: Self { self }
    var symbol: String {
        switch self { case .same: "checkmark.circle"; case .different: "exclamationmark.circle"; case .onlyLeft: "arrow.left"; case .onlyRight: "arrow.right"; case .unavailable: "questionmark.circle" }
    }
}

enum CompareEntryKind: String, Sendable { case file = "File", directory = "Folder", symbolicLink = "Symbolic link", other = "Special item" }

struct CompareEntry: Equatable, Sendable {
    let relativePath: String
    let kind: CompareEntryKind
    let stamp: FileEntryStamp
    var size: Int64? { kind == .file ? stamp.size : nil }
    var modified: Date { Date(timeIntervalSince1970: Double(stamp.modifiedSeconds) + Double(stamp.modifiedNanoseconds) / 1e9) }
}

struct FolderCompareRow: Identifiable, Sendable {
    // Literal UTF-8 keys retain case/normalization differences across filesystems.
    var id: Data { Data(relativePath.utf8) }
    let relativePath: String
    let left: CompareEntry?
    let right: CompareEntry?
    let metadataStatus: FolderCompareStatus
    var status: FolderCompareStatus
    var detail: String
    var leftSHA256: String?
    var rightSHA256: String?
    var hashedAt: Date?
    var canHash: Bool { left?.kind == .file && right?.kind == .file }
}

struct FolderComparison: Sendable {
    let leftRoot: URL
    let rightRoot: URL
    let scannedAt: Date
    var rows: [FolderCompareRow]
}

struct FolderCompareProgress: Sendable {
    let message: String
    var entries: Int = 0
    var hash: HashProgress?
}

protocol FolderComparing: Sendable {
    func compare(_ left: URL, _ right: URL, progress: @escaping @Sendable (FolderCompareProgress) async -> Void) async throws -> FolderComparison
    func hash(_ row: FolderCompareRow, in comparison: FolderComparison,
              progress: @escaping @Sendable (FolderCompareProgress) async -> Void) async throws -> FolderCompareRow
}

enum FolderCompareFailure: LocalizedError {
    case invalidRoot, changed, depth, invalidName, invalidHash
    var errorDescription: String? {
        switch self {
        case .invalidRoot: String(localized: "Choose two regular folders. A symbolic link or a nonlocal cloud folder cannot be a comparison root.")
        case .changed: String(localized: "An entry changed or became unavailable since the scan. Run Compare Metadata again.")
        case .depth: String(localized: "The directory nesting exceeds the safe comparison depth. Choose a smaller subtree.")
        case .invalidName: String(localized: "A filename cannot be represented as UTF-8. The comparison is incomplete; no result was published.")
        case .invalidHash: String(localized: "The hash provider did not return a valid SHA-256 value and byte count.")
        }
    }
}
