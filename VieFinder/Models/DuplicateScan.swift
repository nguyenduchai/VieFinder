import Foundation

enum DuplicateDetectionMode: String, CaseIterable, Identifiable, Sendable {
    case candidates = "Candidates: name + size"
    case exact = "Exact: SHA-256"
    var id: Self { self }
}

struct DuplicateGroup: Identifiable, Sendable {
    let id = UUID()
    let files: [CompareEntry]
    let sha256: String?
}

struct DuplicateScan: Sendable {
    let root: URL
    let mode: DuplicateDetectionMode
    let completedAt: Date
    let filesScanned: Int
    let aliasesOmitted: Int
    let nonregularOmitted: Int
    let filesHashed: Int
    let groups: [DuplicateGroup]
    var rows: [DuplicateReviewRow] {
        groups.enumerated().flatMap { index, group in
            group.files.map { DuplicateReviewRow(groupNumber: index + 1, entry: $0, sha256: group.sha256) }
        }
    }
}

struct DuplicateReviewRow: Identifiable, Sendable {
    var id: Data { Data(entry.relativePath.utf8) }
    let groupNumber: Int
    let entry: CompareEntry
    let sha256: String?
}

struct DuplicateScanProgress: Sendable {
    let message: String
    var fileIndex: Int = 0
    var fileCount: Int = 0
    var hash: HashProgress?
}

protocol DuplicateFinding: Sendable {
    func find(in root: URL, mode: DuplicateDetectionMode,
              progress: @escaping @Sendable (DuplicateScanProgress) async -> Void) async throws -> DuplicateScan
}

enum DuplicateScanFailure: LocalizedError {
    case invalidMetadata, invalidHash
    case tree(FolderCompareFailure)
    var errorDescription: String? {
        switch self {
        case .tree(let failure):
            switch failure {
            case .invalidRoot: String(localized: "Choose a regular local folder. Symbolic links and nonlocal cloud folders cannot be scan roots.")
            case .changed: String(localized: "A file or folder changed or became unavailable. Start a new duplicate scan.")
            case .depth: String(localized: "Directory nesting exceeds the safe scan depth. Choose a smaller subtree.")
            case .invalidName: String(localized: "A filename cannot be represented as UTF-8. The scan is incomplete; no result was published.")
            case .invalidHash: String(localized: "The SHA-256 result was invalid. No duplicate result was published.")
            }
        case .invalidMetadata: String(localized: "A file has an invalid size. The scan is incomplete; no duplicate result was published.")
        case .invalidHash: String(localized: "A file did not return a valid SHA-256 and byte count. No duplicate result was published.")
        }
    }
}
