import Foundation

enum RenameDateSource: String, CaseIterable, Identifiable, Sendable {
    case none = "None", today = "Today", created = "Created", modified = "Modified"
    var id: Self { self }
}

/// Literal transformations of the name only. No regular expressions or content reads.
struct BatchRenameRules: Equatable, Sendable {
    var prefix = ""
    var suffix = ""
    var keepOriginal = true
    var preserveExtension = true
    var find = ""
    var replacement = ""
    var useCounter = false
    // Keep editable text so invalid native-field input cannot silently reuse an older integer.
    var counterStart = "1"
    var counterStep = "1"
    var counterWidth = "3"
    var dateSource: RenameDateSource = .none

    func name(for item: FileItem, index: Int, now: Date, dates: (created: Date, modified: Date)? = nil) throws -> String {
        let ext = preserveExtension && (!item.isDirectory || item.isPackage) ? (item.name as NSString).pathExtension : ""
        let stem = ext.isEmpty ? item.name : (item.name as NSString).deletingPathExtension
        var parts: [String] = []
        if keepOriginal { parts.append(find.isEmpty ? stem : stem.replacingOccurrences(of: find, with: replacement)) }
        if dateSource != .none {
            let date: Date?
            switch dateSource {
            case .none: date = nil
            case .today: date = now
            case .created: date = dates?.created ?? item.creationDate
            case .modified: date = dates?.modified ?? item.modificationDate
            }
            guard let date else { throw BatchRenameFailure(String(localized: "The requested date is unavailable.")) }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyy-MM-dd"
            parts.append(formatter.string(from: date))
        }
        if useCounter {
            guard let start = Int(counterStart), let step = Int(counterStep), let width = Int(counterWidth),
                  start >= 0, step > 0, (1...12).contains(width) else {
                throw BatchRenameFailure(String(localized: "Counter start must be nonnegative, step positive, and width 1–12."))
            }
            let (offset, multiplied) = index.multipliedReportingOverflow(by: step)
            let (value, added) = start.addingReportingOverflow(offset)
            guard !multiplied, !added else { throw BatchRenameFailure(String(localized: "The counter exceeds its supported range.")) }
            let number = String(value)
            parts.append(String(repeating: "0", count: max(0, width - number.count)) + number)
        }
        return prefix + parts.filter { !$0.isEmpty }.joined(separator: "_") + suffix + (ext.isEmpty ? "" : "." + ext)
    }
}

struct BatchRenameRow: Identifiable, Sendable {
    let id: UUID
    let original: String
    let proposed: String
    let stamp: FileEntryStamp
    var issue: String?
    var changes: Bool { original != proposed }
}

struct BatchRenamePreview: Sendable {
    let root: URL
    let parent: FileEntryStamp
    let rules: BatchRenameRules
    let recordedAt: Date
    let rows: [BatchRenameRow]
    var canApply: Bool { rows.contains(where: \.changes) && rows.allSatisfy { $0.issue == nil } }
}

struct BatchRenameApplied: Sendable {
    let id: UUID
    let original: String
    let renamed: String
    /// Nil means a post-rename entry could not be verified; never guess its identity for Undo.
    let stamp: FileEntryStamp?
}

struct BatchRenameJournal: Sendable {
    let root: URL
    let parent: FileEntryStamp
    let entries: [BatchRenameApplied]
}

struct BatchRenameOutcome: Sendable {
    let journal: BatchRenameJournal?
    let failure: String?
    let operations: [FileOperation]
}

struct BatchRenameFailure: LocalizedError, Sendable {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

protocol BatchRenaming: Sendable {
    func preview(_ items: [FileItem], rules: BatchRenameRules) async throws -> BatchRenamePreview
    func apply(_ preview: BatchRenamePreview) async -> BatchRenameOutcome
    func undo(_ journal: BatchRenameJournal) async -> BatchRenameOutcome
}
