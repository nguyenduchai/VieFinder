import Foundation

/// VieFinder uses SHA-256 for every hash: the Inspector, copy verification and Evidence.
enum HashAlgorithm: String, CaseIterable, Identifiable, Sendable {
    case sha256
    var id: Self { self }
    var title: String { "SHA-256" }
}

struct HashProgress: Equatable, Sendable {
    let completedBytes: Int64
    let totalBytes: Int64
    var fraction: Double { totalBytes == 0 ? 0 : min(1, Double(completedBytes) / Double(totalBytes)) }
}

struct FileHash: Equatable, Sendable {
    let algorithm: HashAlgorithm
    let hex: String
    let byteCount: Int64
    let calculatedAt: Date
}

enum HashFailure: LocalizedError, Equatable {
    case regularFileRequired, localCopyRequired, changedDuringRead
    var errorDescription: String? {
        switch self {
        case .regularFileRequired: String(localized: "Select one regular file. Folders, packages, symbolic links and special files cannot be hashed.")
        case .localCopyRequired: String(localized: "Hash requires a confirmed local copy. Use Download from iCloud, wait for availability, then try again.")
        case .changedDuringRead: String(localized: "The file changed or was replaced while being read. No hash was retained. Refresh and calculate again.")
        }
    }
}
