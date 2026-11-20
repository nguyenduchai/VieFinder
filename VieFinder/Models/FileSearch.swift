import Foundation

enum FileSearchScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case workspace = "Workspace", folder = "Current Folder"
    var id: Self { self }
}
enum FileSearchKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case all = "All items", files = "Files", folders = "Folders"
    var id: Self { self }
}

/// Metadata predicates only; dates describe inclusive Gregorian calendar days in UTC.
struct FileSearchQuery: Codable, Equatable, Sendable {
    var filename = ""
    var fileExtension = ""
    var kind: FileSearchKind = .all
    var minimumBytes: Int64?
    var maximumBytes: Int64?
    var modifiedFromDay: Date?
    var modifiedThroughDay: Date?

    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian); value.timeZone = .gmt; return value
    }
    func normalized() throws -> Self {
        var value = self
        value.filename = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        value.fileExtension = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.fileExtension.hasPrefix(".") { value.fileExtension.removeFirst() }
        guard value.filename.count <= 512, value.fileExtension.count <= 128,
              (value.filename + value.fileExtension).rangeOfCharacter(from: .controlCharacters) == nil,
              !value.fileExtension.contains("/"), !value.fileExtension.contains(":"), !value.fileExtension.contains(".") else {
            throw FileSearchFailure(String(localized: "Use a literal filename and a single extension such as pdf, without control characters."))
        }
        guard minimumBytes.map({ $0 >= 0 }) ?? true, maximumBytes.map({ $0 >= 0 }) ?? true,
              minimumBytes == nil || maximumBytes == nil || (minimumBytes ?? 0) <= (maximumBytes ?? 0) else {
            throw FileSearchFailure(String(localized: "Size bounds must be nonnegative bytes, with minimum no greater than maximum."))
        }
        for date in [modifiedFromDay, modifiedThroughDay].compactMap({ $0 }) {
            guard date.timeIntervalSinceReferenceDate.isFinite, date >= .distantPast, date <= .distantFuture else { throw FileSearchFailure(String(localized: "The date filter is outside the supported calendar range.")) }
        }
        value.modifiedFromDay = modifiedFromDay.map(Self.calendar.startOfDay)
        value.modifiedThroughDay = modifiedThroughDay.map(Self.calendar.startOfDay)
        if let from = value.modifiedFromDay, let through = value.modifiedThroughDay, from > through {
            throw FileSearchFailure(String(localized: "The first modified date must not be after the last date."))
        }
        guard kind != .folders || (value.fileExtension.isEmpty && minimumBytes == nil && maximumBytes == nil) else {
            throw FileSearchFailure(String(localized: "Folder sizes are not calculated. Clear size/extension filters to search folders."))
        }
        guard !value.filename.isEmpty || !value.fileExtension.isEmpty || kind != .all || minimumBytes != nil || maximumBytes != nil || modifiedFromDay != nil || modifiedThroughDay != nil else {
            throw FileSearchFailure(String(localized: "Enter a filename or at least one filter, then press Search."))
        }
        return value
    }
}

/// A Smart Folder stores a query, never copies of files or historical results.
struct FileSearchDefinition: Codable, Equatable, Sendable {
    var scope: FileSearchScope
    var folderURL: URL?
    var query: FileSearchQuery
    func validate() throws {
        _ = try query.normalized()
        guard scope == .folder ? folderURL.map({ $0.isFileURL && $0.path.hasPrefix("/") }) == true : folderURL == nil else {
            throw FileSearchFailure(String(localized: "The saved search scope is invalid."))
        }
    }
}
struct SavedFileSearch: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var definition: FileSearchDefinition
    var isValid: Bool { WorkspaceArchive.validName(name) && (try? definition.validate()) != nil }
}
struct FileSearchRequest: Sendable {
    let roots: [URL]
    let query: FileSearchQuery
}
struct FileSearchHit: Identifiable, Sendable {
    let root: URL
    let entry: CompareEntry
    var url: URL { root.appendingPathComponent(entry.relativePath).standardizedFileURL }
    var id: Data { Data(url.path.utf8) }
    var name: String { url.lastPathComponent }
}
struct FileSearchSnapshot: Sendable {
    let roots: [URL]
    let query: FileSearchQuery
    let completedAt: Date
    let entriesScanned: Int
    let hits: [FileSearchHit]
}
struct FileSearchProgress: Sendable {
    let root: URL
    let rootIndex: Int
    let rootCount: Int
    let entriesScanned: Int
}
struct FileSearchFailure: LocalizedError, Sendable {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
protocol FileSearching: Sendable {
    func search(_ request: FileSearchRequest, progress: @escaping @Sendable (FileSearchProgress) async -> Void) async throws -> FileSearchSnapshot
    func validate(_ hit: FileSearchHit) async throws
}
