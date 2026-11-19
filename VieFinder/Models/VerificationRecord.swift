import Foundation

enum VerificationStatus: String, Sendable {
    case verified = "VERIFIED", failed = "VERIFICATION FAILED", cancelled = "CANCELLED", skipped = "SKIPPED"
}

enum VerificationStage: String, Sendable {
    case source = "Calculating source SHA-256", copy = "Copying file", destination = "Calculating destination SHA-256"
}

/// A historical result for one invocation, never a persistent integrity badge.
struct VerificationRecord: Identifiable, Sendable {
    let id = UUID()
    let source: URL
    var destination: URL
    var size: Int64?
    var creationDate: Date?
    var modificationDate: Date?
    var sourceHash: String?
    var destinationHash: String?
    var status: VerificationStatus = .failed
    var detail = ""
    var copyCommitted = false
    var verifiedAt = Date()
    let applicationVersion: String
}
