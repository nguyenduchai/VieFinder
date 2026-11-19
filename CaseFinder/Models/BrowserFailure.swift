import Foundation

struct BrowserFailure: LocalizedError, Identifiable, Sendable {
    let id = UUID()
    let title: String
    let reason: String
    let url: URL?

    var errorDescription: String? { "\(title)\n\(reason)" }
}
