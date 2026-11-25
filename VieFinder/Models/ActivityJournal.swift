import Darwin
import Foundation
import Observation

/// What one journal entry did. Raw values are stored on disk and exported to CSV.
enum ActivityKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case rename, batchRename, move, copy, duplicate, newFolder, trash, evidenceCopy
    var id: Self { self }

    /// Filter title in the Activity Log window.
    var filterTitle: String {
        switch self {
        case .rename: String(localized: "Rename")
        case .batchRename: String(localized: "Batch Rename")
        case .move: String(localized: "Move")
        case .copy: String(localized: "Copy")
        case .duplicate: String(localized: "Duplicate")
        case .newFolder: String(localized: "New Folder")
        case .trash: String(localized: "Trash")
        case .evidenceCopy: String(localized: "Evidence Copy")
        }
    }

    var symbol: String {
        switch self {
        case .rename, .batchRename: "pencil"
        case .move: "arrow.right"
        case .copy, .duplicate: "doc.on.doc"
        case .newFolder: "folder.badge.plus"
        case .trash: "trash"
        case .evidenceCopy: "checkmark.shield"
        }
    }
}

/// Whether an entry is an original action or one produced by Undo/Redo.
enum ActivityRole: String, Codable, Sendable { case original, undo, redo }

/// Identity of an item right after VieFinder changed it. Undo refuses to touch
/// an entry whose identity no longer matches (another app replaced or edited it).
struct ActivityStamp: Codable, Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int
    let modifiedNanoseconds: Int
    let isDirectory: Bool

    enum Lookup: Equatable, Sendable { case missing, unreadable(Int32), found(ActivityStamp) }

    nonisolated static func lookup(_ url: URL) -> Lookup {
        var value = stat()
        guard lstat(url.path, &value) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .missing : .unreadable(errno) }
        return .found(ActivityStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
                                    modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
                                    isDirectory: (value.st_mode & S_IFMT) == S_IFDIR))
    }

    nonisolated static func read(_ url: URL) -> ActivityStamp? {
        if case let .found(stamp) = lookup(url) { return stamp }
        return nil
    }

    /// Folders change their modification date whenever their contents change, so
    /// only the entry identity is compared for them.
    func matches(_ other: ActivityStamp) -> Bool {
        guard device == other.device, inode == other.inode, isDirectory == other.isDirectory else { return false }
        return isDirectory || (size == other.size && modifiedSeconds == other.modifiedSeconds && modifiedNanoseconds == other.modifiedNanoseconds)
    }
}

/// One file or folder changed by an entry.
struct ActivityItem: Codable, Equatable, Sendable {
    enum Change: String, Codable, Sendable {
        /// Renamed or moved from `original` to `result`.
        case relocated
        /// Moved to the Trash; `result` is the item inside the Trash.
        case trashed
        /// Newly created at `result` (copy, duplicate, new folder).
        case created
    }
    var change: Change
    var original: URL?
    var result: URL
    var stamp: ActivityStamp?
    /// The operation replaced an existing item, which went to the Trash.
    var replacedExisting = false
}

struct ActivityEntry: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var date = Date()
    var workspaceID: UUID
    var kind: ActivityKind
    var role: ActivityRole = .original
    /// For Undo/Redo entries: the entry they reversed.
    var relatedID: UUID?
    var items: [ActivityItem] = []
    /// Items requested, including skipped and failed ones.
    var requested: Int
    var completed: Int
    var skipped = 0
    var blocked = 0
    var failure: String?
    var sourceFolder: URL?
    var destinationFolder: URL?
    /// Item names that were skipped or blocked, for the detail view.
    var notes: [String] = []
    /// Evidence copies: verified count and algorithm.
    var verified: Int?
    var algorithm: String?
    /// More items changed than the journal keeps; automatic Undo is unavailable.
    var truncated = false
    var undoneBy: UUID?
    var undoneAt: Date?

    enum Outcome: String, CaseIterable, Sendable, Identifiable {
        case completed, warning, failed, undone
        var id: Self { self }
        var title: String {
            switch self {
            case .completed: String(localized: "Completed")
            case .warning: String(localized: "With warnings")
            case .failed: String(localized: "Failed")
            case .undone: String(localized: "Undone")
            }
        }
    }

    var outcome: Outcome {
        if undoneBy != nil { return .undone }
        if failure != nil && completed == 0 { return .failed }
        if failure != nil || skipped > 0 || blocked > 0 || (verified.map { $0 < requested } ?? false) { return .warning }
        return .completed
    }

    var replacedExisting: Bool { items.contains { $0.replacedExisting } }

    /// A short title in the current interface language.
    var title: String {
        let base = Self.baseTitle(kind, count: role == .original ? requested : max(completed, 1), name: singleName)
        switch role {
        case .original: return base
        case .undo: return String(localized: "Undo: \(base)")
        case .redo: return String(localized: "Redo: \(base)")
        }
    }

    /// Title of the action itself without the Undo/Redo prefix, used in menu items.
    var actionTitle: String { Self.baseTitle(kind, count: requested, name: singleName) }

    private var singleName: String? {
        guard requested == 1, let item = items.first else { return nil }
        return (kind == .rename ? item.original : nil)?.lastPathComponent ?? item.result.lastPathComponent
    }

    static func baseTitle(_ kind: ActivityKind, count: Int, name: String?) -> String {
        if let name, count == 1 {
            switch kind {
            case .rename: return String(localized: "Rename “\(name)”")
            case .batchRename: return String(localized: "Batch rename “\(name)”")
            case .move: return String(localized: "Move “\(name)”")
            case .copy: return String(localized: "Copy “\(name)”")
            case .duplicate: return String(localized: "Duplicate “\(name)”")
            case .newFolder: return String(localized: "New folder “\(name)”")
            case .trash: return String(localized: "Move “\(name)” to Trash")
            case .evidenceCopy: return String(localized: "Copy as Evidence “\(name)”")
            }
        }
        switch kind {
        case .rename: return String(localized: "Rename \(count) items")
        case .batchRename: return String(localized: "Batch rename \(count) items")
        case .move: return String(localized: "Move \(count) items")
        case .copy: return String(localized: "Copy \(count) items")
        case .duplicate: return String(localized: "Duplicate \(count) items")
        case .newFolder: return String(localized: "Create \(count) folders")
        case .trash: return String(localized: "Move \(count) items to Trash")
        case .evidenceCopy: return String(localized: "Copy \(count) items as Evidence")
        }
    }

    /// One-line context such as "Downloads → 02 Working Copies".
    var route: String {
        let source = sourceFolder?.lastPathComponent, destination = destinationFolder?.lastPathComponent
        switch (source, destination) {
        case let (source?, destination?) where source != destination: return "\(source) → \(destination)"
        case let (source?, _): return source
        case let (nil, destination?): return destination
        default: return ""
        }
    }

    var resultText: String {
        switch outcome {
        case .undone: return String(localized: "Undone")
        case .failed: return String(localized: "Failed")
        case .completed:
            if kind == .evidenceCopy { return String(localized: "Verified") }
            return String(localized: "Done")
        case .warning:
            if let verified, verified < requested { return String(localized: "\(requested - verified) not verified") }
            let left = skipped + blocked + (failure == nil ? 0 : max(requested - completed - skipped - blocked, 1))
            return String(localized: "\(left) not changed")
        }
    }
}

/// Why an entry cannot be undone automatically, or nil when it can.
enum ActivityUndoBlock: Equatable, Sendable {
    case evidence, replaced, truncated, nothingChanged, expired, tooOld, alreadyUndone

    var reason: String {
        switch self {
        case .evidence: String(localized: "Evidence copies are never undone automatically. Review them in the verification report.")
        case .replaced: String(localized: "This operation replaced an existing item. Restore it from the Trash in Finder if needed.")
        case .truncated: String(localized: "Too many items changed for automatic Undo.")
        case .nothingChanged: String(localized: "Nothing was changed.")
        case .expired: String(localized: "Undo is available for 7 days.")
        case .tooOld: String(localized: "Undo is available for the 50 most recent operations.")
        case .alreadyUndone: String(localized: "Already undone.")
        }
    }
}

/// State of the Undo/Redo review sheet: checking, ready, running, then the result.
struct ActivityUndoSheet: Identifiable {
    var id: UUID { entry.id }
    var plan: ActivityUndoPlan?
    let entry: ActivityEntry
    var isRunning = false
    var result: ActivityEntry?
    var isRedo: Bool { entry.role == .undo }
}

/// The local Activity Log: what VieFinder changed, kept on this Mac only.
/// It is an operational log for review and recovery, not a legal audit trail.
@MainActor
@Observable
final class ActivityJournal {
    static let undoWindow: TimeInterval = 7 * 24 * 60 * 60
    static let undoDepth = 50
    static let maximumEntries = 5000
    static let maximumItems = 1000

    private(set) var entries: [ActivityEntry] = []
    private(set) var loadFailure: String?
    private(set) var isLoaded = false
    var retentionDays: Int { didSet { if oldValue != retentionDays { prune(); scheduleSave() } } }
    private let url: URL?
    private let now: @MainActor () -> Date
    private var saveTask: Task<Void, Never>?

    init(url: URL?, retentionDays: Int = 90, now: @escaping @MainActor () -> Date = { Date() }) {
        self.url = url; self.retentionDays = retentionDays; self.now = now
    }

    nonisolated static var defaultURL: URL {
        WorkspaceStore.defaultURL.deletingLastPathComponent().appendingPathComponent("activity.json")
    }

    func load() async {
        guard !isLoaded else { return }
        defer { isLoaded = true }
        guard let url else { return }
        let loaded: Result<[ActivityEntry], Error> = await Task.detached {
            do {
                guard FileManager.default.fileExists(atPath: url.path) else { return .success([]) }
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
                return .success(try decoder.decode([ActivityEntry].self, from: data))
            } catch { return .failure(error) }
        }.value
        switch loaded {
        case let .success(stored):
            // Entries recorded before loading finished stay on top.
            let known = Set(entries.map(\.id))
            entries = (entries + stored.filter { !known.contains($0.id) }).sorted { $0.date > $1.date }
            prune()
        case let .failure(error):
            loadFailure = error.localizedDescription
        }
    }

    // MARK: Recording

    @discardableResult
    func record(_ entry: ActivityEntry) -> ActivityEntry {
        var entry = entry
        if entry.items.count > Self.maximumItems { entry.items = []; entry.truncated = true }
        entries.insert(entry, at: 0)
        if entries.count > Self.maximumEntries { entries.removeLast(entries.count - Self.maximumEntries) }
        scheduleSave()
        return entry
    }

    /// Records an Undo/Redo result and marks the reversed entry.
    @discardableResult
    func recordReversal(of target: ActivityEntry, items: [ActivityItem], blocked: [String], failure: String?) -> ActivityEntry {
        let entry = ActivityEntry(workspaceID: target.workspaceID, kind: target.kind,
                                  role: target.role == .undo ? .redo : .undo, relatedID: target.id,
                                  items: items, requested: target.items.count, completed: items.count,
                                  blocked: blocked.count, failure: failure,
                                  sourceFolder: target.destinationFolder, destinationFolder: target.sourceFolder, notes: blocked)
        if !items.isEmpty, let index = entries.firstIndex(where: { $0.id == target.id }) {
            entries[index].undoneBy = entry.id; entries[index].undoneAt = now()
        }
        return record(entry)
    }

    func clear() {
        entries = []
        scheduleSave()
    }

    // MARK: Queries

    func entries(for workspaceID: UUID?) -> [ActivityEntry] {
        guard let workspaceID else { return entries }
        return entries.filter { $0.workspaceID == workspaceID }
    }

    func entry(_ id: UUID) -> ActivityEntry? { entries.first { $0.id == id } }

    func undoBlock(_ entry: ActivityEntry) -> ActivityUndoBlock? {
        if entry.undoneBy != nil { return .alreadyUndone }
        if entry.kind == .evidenceCopy { return .evidence }
        if entry.truncated { return .truncated }
        if entry.replacedExisting { return .replaced }
        if entry.items.isEmpty { return .nothingChanged }
        if now().timeIntervalSince(entry.date) > Self.undoWindow { return .expired }
        let recent = entries.lazy.filter { $0.kind != .evidenceCopy && !$0.items.isEmpty }.prefix(Self.undoDepth)
        if !recent.contains(where: { $0.id == entry.id }) { return .tooOld }
        return nil
    }

    func canUndo(_ entry: ActivityEntry) -> Bool { undoBlock(entry) == nil }

    /// ⌘Z: the newest action (or Redo) in this Workspace that has not been undone.
    func undoTarget(for workspaceID: UUID) -> ActivityEntry? {
        entries.first { $0.workspaceID == workspaceID && $0.role != .undo && $0.undoneBy == nil && !$0.items.isEmpty && $0.kind != .evidenceCopy }
            .flatMap { canUndo($0) ? $0 : nil }
    }

    /// ⇧⌘Z: available only while the newest entry in this Workspace is an Undo.
    func redoTarget(for workspaceID: UUID) -> ActivityEntry? {
        guard let latest = entries.first(where: { $0.workspaceID == workspaceID }), latest.role == .undo, canUndo(latest) else { return nil }
        return latest
    }

    // MARK: Persistence

    private func prune() {
        let limit = now().addingTimeInterval(-Double(max(retentionDays, 1)) * 24 * 60 * 60)
        entries.removeAll { $0.date < limit }
    }

    private func scheduleSave() {
        guard let url else { return }
        let snapshot = entries
        let previous = saveTask
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic])
        }
    }

    /// Waits for pending writes (tests and termination).
    func flush() async { await saveTask?.value }
}

extension ActivityItem {
    /// Describes a completed file operation. Read right after it completes, while
    /// folder access is still held, so the recorded identity is the new item's.
    static func completed(_ operation: FileOperation, destination: URL?, replaced: URL?) -> ActivityItem? {
        guard let destination else { return nil }
        let stamp = ActivityStamp.read(destination)
        switch operation {
        case let .rename(url, _), let .move(url, _):
            return ActivityItem(change: .relocated, original: url, result: destination, stamp: stamp, replacedExisting: replaced != nil)
        case .copy, .duplicate, .newFolder:
            return ActivityItem(change: .created, original: operation.source, result: destination, stamp: stamp, replacedExisting: replaced != nil)
        case let .trash(url):
            return ActivityItem(change: .trashed, original: url, result: destination, stamp: stamp, replacedExisting: replaced != nil)
        }
    }
}

extension ActivityEntry {
    /// Builds an entry for one submitted batch of file operations.
    static func batch(_ requested: [FileOperation], items: [ActivityItem], workspaceID: UUID,
                      skipped: Int, notes: [String], failure: String?) -> ActivityEntry? {
        guard let first = requested.first else { return nil }
        let kind: ActivityKind
        var sourceFolder: URL?, destinationFolder: URL?
        switch first {
        case let .rename(url, _): kind = .rename; sourceFolder = url.deletingLastPathComponent()
        case let .move(url, to): kind = .move; sourceFolder = url.deletingLastPathComponent(); destinationFolder = to
        case let .copy(url, to): kind = .copy; sourceFolder = url.deletingLastPathComponent(); destinationFolder = to
        case let .duplicate(url): kind = .duplicate; sourceFolder = url.deletingLastPathComponent()
        case let .newFolder(directory, _): kind = .newFolder; destinationFolder = directory
        case let .trash(url): kind = .trash; sourceFolder = url.deletingLastPathComponent()
        }
        guard !items.isEmpty || failure != nil || skipped > 0 else { return nil }
        return ActivityEntry(workspaceID: workspaceID, kind: kind, items: items, requested: requested.count,
                             completed: items.count, skipped: skipped, failure: failure,
                             sourceFolder: sourceFolder, destinationFolder: destinationFolder, notes: notes)
    }
}
