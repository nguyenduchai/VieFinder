import Foundation

struct FileShelfEntry: Identifiable, Equatable, Sendable {
    let url: URL
    let stamp: FileEntryStamp
    var id: Data { Data(url.path.utf8) }
    var name: String { url.lastPathComponent }
}

struct FileShelfReview: Identifiable {
    let id = UUID()
    let workspaceID: UUID
    let paneID: UUID
    let tabID: UUID
    let entries: [FileShelfEntry]
    let destination: URL
    let move: Bool
}

protocol FileShelfChecking: Sendable {
    func capture(_ urls: [URL]) async throws -> [FileShelfEntry]
    func validate(_ entry: FileShelfEntry) async throws
}

struct FileShelfFailure: LocalizedError, Sendable {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
