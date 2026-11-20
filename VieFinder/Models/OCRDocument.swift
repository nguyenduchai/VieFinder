import CryptoKit
import Foundation

enum OCRLimits {
    static let inputBytes: Int64 = 512 * 1024 * 1024
    static let pages = 2_000
    static let pageTextBytes = 256 * 1024
    static let documentTextBytes = 4 * 1024 * 1024
    static let indexFileBytes = 16 * 1024 * 1024
    static let documents = 1_000
    static let searchHits = 500
    static let rasterEdge = 3_000
}

struct OCRFingerprint: Codable, Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int
    let modifiedNanoseconds: Int
    let changedSeconds: Int
    let changedNanoseconds: Int
}

struct OCRSource: Codable, Equatable, Sendable {
    let url: URL
    let parentDevice: Int32
    let parentInode: UInt64
    let fingerprint: OCRFingerprint
    var key: String { SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined() }
    var isValid: Bool {
        url.isFileURL && url.path.hasPrefix("/") && !url.lastPathComponent.isEmpty &&
        url == url.standardizedFileURL && fingerprint.size >= 0 && fingerprint.size <= OCRLimits.inputBytes &&
        (0..<1_000_000_000).contains(fingerprint.modifiedNanoseconds) && (0..<1_000_000_000).contains(fingerprint.changedNanoseconds)
    }
}

enum OCRDocumentKind: String, Codable, Sendable { case pdf, image }
struct OCRPage: Codable, Equatable, Sendable {
    let number: Int
    let text: String
    let meanLineConfidence: Float?
}
struct OCRDocument: Codable, Equatable, Sendable {
    var version = 1
    let workspaceID: UUID
    let source: OCRSource
    let kind: OCRDocumentKind
    let recognizedAt: Date
    let visionRevision: Int
    let languages: [String]
    let pages: [OCRPage]

    func validate(for workspaceID: UUID) throws {
        guard version == 1, self.workspaceID == workspaceID, source.isValid,
              recognizedAt.timeIntervalSinceReferenceDate.isFinite, visionRevision > 0,
              !languages.isEmpty, languages.count <= 100, languages.allSatisfy({ !$0.isEmpty && $0.count <= 64 }),
              (1...OCRLimits.pages).contains(pages.count) else { throw OCRFailure(String(localized: "The local OCR index is invalid or unsupported. Clear this Workspace's index and explicitly OCR its documents again.")) }
        var total = 0
        for (offset, page) in pages.enumerated() {
            let count = page.text.utf8.count
            guard page.number == offset + 1, count <= OCRLimits.pageTextBytes,
                  page.meanLineConfidence.map({ $0.isFinite && (0...1).contains($0) }) ?? true else { throw OCRFailure(String(localized: "The OCR page mapping or text is invalid.")) }
            total += count
            guard total <= OCRLimits.documentTextBytes else { throw OCRFailure(String(localized: "The recognized text exceeds the per-document index limit.")) }
        }
    }
}
struct OCRDocumentSummary: Identifiable, Sendable {
    let source: OCRSource
    let pageCount: Int
    let recognizedAt: Date
    var id: String { source.key }
}
struct OCRProgress: Sendable {
    let page: Int
    let totalPages: Int
    let completedPages: Int
}
struct OCRSearchHit: Identifiable, Sendable {
    let source: OCRSource
    let page: Int
    let snippet: String
    let recognizedAt: Date
    var id: String { source.key + ":" + String(page) }
}
struct OCRSearchResult: Sendable {
    let hits: [OCRSearchHit]
    let totalMatches: Int
    let skippedDocuments: Int
    let searchedDocuments: Int
}
enum OCRJobState: String, Sendable {
    case queued = "Queued", running = "Running", cancelling = "Cancelling", completed = "Indexed", failed = "Failed", cancelled = "Cancelled"
    var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }
}
struct OCRJob: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let language: String
    var state: OCRJobState = .queued
    var progress: OCRProgress?
    var detail = String(localized: "Waiting for Start OCR.")
}
struct OCRFailure: LocalizedError, Sendable {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
protocol OCRRecognizing: Sendable {
    func supportedLanguages() async throws -> [String]
    func recognize(_ url: URL, workspaceID: UUID, language: String,
                   progress: @escaping @Sendable (OCRProgress) async -> Void) async throws -> OCRDocument
    func validate(_ source: OCRSource) async throws
}
protocol OCRIndexing: Sendable {
    func documents(in workspaceID: UUID) async throws -> [OCRDocumentSummary]
    func save(_ document: OCRDocument, in workspaceID: UUID) async throws
    func search(_ query: String, in workspaceID: UUID) async throws -> OCRSearchResult
    func pageText(_ hit: OCRSearchHit, in workspaceID: UUID) async throws -> String
    func clear(_ workspaceID: UUID) async throws
}
