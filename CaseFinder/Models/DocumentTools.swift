import Foundation

enum DocumentToolTab: String, CaseIterable, Identifiable { case pdf = "PDF Tools", archive = "Archive Browser & ZIP"; var id: Self { self } }
enum DocumentLimits {
    static let pdfBytes: Int64 = 256 * 1_024 * 1_024
    static let archiveBytes: Int64 = 8 * 1_024 * 1_024 * 1_024
    static let expandedBytes: Int64 = 4 * 1_024 * 1_024 * 1_024
    static let pages = 2_000
    static let entries = 10_000
}
struct DocumentToolFailure: LocalizedError, Sendable {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
struct DocumentInput: Equatable, Sendable {
    let url: URL
    let stamp: OCRFingerprint
}
struct DocumentPage: Identifiable, Equatable, Sendable {
    let id: UUID
    let input: DocumentInput
    let number: Int
    let isImage: Bool
    var rotation: Int = 0
    let label: String
    init(input: DocumentInput, number: Int, isImage: Bool, label: String) {
        id = UUID(); self.input = input; self.number = number; self.isImage = isImage; self.label = label
    }
}
struct ArchiveMember: Identifiable, Equatable, Sendable {
    let path: String
    let isDirectory: Bool
    let size: Int64?
    var id: String { path }
}
struct ArchiveSnapshot: Equatable, Sendable {
    let input: DocumentInput
    let format: String
    let members: [ArchiveMember]
    func children(of folder: String) -> [ArchiveMember] {
        let prefix = folder.isEmpty ? "" : folder + "/"
        var children: [String: ArchiveMember] = [:]
        for member in members where member.path.hasPrefix(prefix) {
            let suffix = String(member.path.dropFirst(prefix.count))
            guard !suffix.isEmpty else { continue }
            let name = String(suffix.split(separator: "/")[0]), path = prefix + name
            if suffix.contains("/") { children[path] = ArchiveMember(path: path, isDirectory: true, size: nil) }
            else if children[path] == nil { children[path] = member }
        }
        return children.values.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }
}
typealias DocumentWriteAuthorization = @Sendable (URL) async throws -> Void
protocol PDFToolsProviding: Sendable {
    func inspect(_ urls: [URL]) async throws -> [DocumentPage]
    func export(_ pages: [DocumentPage], directory: URL, name: String, split: Bool,
                progress: @escaping @Sendable (String) async -> Void) async throws -> URL
}
protocol ArchiveProviding: Sendable {
    func inspect(_ url: URL) async throws -> ArchiveSnapshot
    func extract(_ snapshot: ArchiveSnapshot, selected: Set<String>, directory: URL, name: String,
                 progress: @escaping @Sendable (String) async -> Void) async throws -> URL
    func createZIP(_ urls: [URL], directory: URL, name: String,
                   progress: @escaping @Sendable (String) async -> Void) async throws -> URL
}
