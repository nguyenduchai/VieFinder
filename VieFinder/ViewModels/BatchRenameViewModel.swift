import Foundation
import Observation

/// One captured selection and one session-only Undo journal owned by the originating sheet.
@MainActor
@Observable
final class BatchRenameViewModel {
    private let items: [FileItem]
    private let service: any BatchRenaming
    private let session: FileOperationSession
    private let unavailable: @MainActor (URL) -> URL?
    private let didFinish: @MainActor ([FileOperation]) async -> Void
    private var task: Task<Void, Never>?
    private var revision = UUID()
    private(set) var preview: BatchRenamePreview?
    private(set) var journal: BatchRenameJournal?
    private(set) var isBusy = false
    private(set) var isApplying = false
    private(set) var failure: String?
    var activity: ActivityJournal?
    var activityWorkspaceID: UUID?
    private var activityEntryID: UUID?
    private(set) var message = String(localized: "Edit the rules, then Preview. No names change until you click Apply.")
    var rules = BatchRenameRules() {
        didSet {
            guard rules != oldValue else { return }
            revision = UUID(); preview = nil; failure = nil
            if !isBusy { message = String(localized: "Rules changed. Preview again before Apply.") }
        }
    }
    var root: URL? { items.first?.url.deletingLastPathComponent() }
    var count: Int { items.count }
    var canPreview: Bool { !isBusy && journal == nil && !items.isEmpty }
    var canApply: Bool { !isBusy && journal == nil && preview?.rules == rules && preview?.canApply == true }
    var canUndo: Bool { !isBusy && journal != nil }
    var canEdit: Bool { !isBusy && journal == nil }
    var remainingPaths: [URL] { journal.map { value in value.entries.map { value.root.appendingPathComponent($0.renamed) } } ?? [] }

    init(items: [FileItem], service: any BatchRenaming, session: FileOperationSession,
         unavailable: @escaping @MainActor (URL) -> URL? = { _ in nil },
         didFinish: @escaping @MainActor ([FileOperation]) async -> Void = { _ in }) {
        self.items = items; self.service = service; self.session = session
        self.unavailable = unavailable; self.didFinish = didFinish
    }

    func makePreview() {
        guard canPreview else { return }
        isBusy = true; failure = nil; preview = nil
        revision = UUID(); let id = revision, rules = rules
        task = Task { [self] in
            let scoped = root?.startAccessingSecurityScopedResource() == true
            defer { if scoped { root?.stopAccessingSecurityScopedResource() }; isBusy = false; task = nil }
            do {
                try checkVolume()
                let value = try await service.preview(items, rules: rules)
                try Task.checkCancellation()
                guard revision == id else { return }
                preview = value
                message = value.canApply ? String(localized: "Review every row. Apply will rename \(value.rows.filter(\.changes).count) item(s).") : String(localized: "No applicable changes. Resolve the row issues or change the rules, then Preview again.")
            } catch { if revision == id { failure = error.localizedDescription; message = String(localized: "Preview incomplete. No names were changed.") } }
        }
    }

    func apply() {
        guard canApply, let preview, session.begin() else { return }
        run(undo: false, preview: preview)
    }
    func undo() {
        guard canUndo, session.begin() else { return }
        run(undo: true, preview: nil)
    }
    func cancel() {
        guard isBusy else { return }
        task?.cancel()
        message = isApplying ? String(localized: "Cancelling. Waiting for recovery and pane refresh…") : String(localized: "Cancelling preview…")
    }
    func storageDidUnmount(_ volume: URL) {
        guard let root, storageContains(volume, root) || storageContains(root, volume) else { return }
        cancel(); preview = nil; failure = String(localized: "The source volume disconnected. Review the actual names after reconnecting.")
    }

    private func run(undo: Bool, preview: BatchRenamePreview?) {
        isBusy = true; isApplying = true; failure = nil
        message = undo ? String(localized: "Undoing batch…") : String(localized: "Applying reviewed names…")
        let savedJournal = journal
        task = Task { [self] in
            let scoped = root?.startAccessingSecurityScopedResource() == true
            defer {
                if scoped { root?.stopAccessingSecurityScopedResource() }
                session.end(); isApplying = false; isBusy = false; task = nil
            }
            do { try checkVolume() }
            catch { failure = error.localizedDescription; self.preview = nil; return }
            let outcome: BatchRenameOutcome
            if undo, let savedJournal { outcome = await service.undo(savedJournal) }
            else if let preview { outcome = await service.apply(preview) }
            else { return }
            journal = outcome.journal; failure = outcome.failure; self.preview = nil
            recordActivity(undo: undo, before: savedJournal, preview: preview, outcome: outcome)
            if let error = outcome.failure { message = error }
            else { message = undo ? String(localized: "Batch undone. Original names restored.") : String(localized: "Batch applied. Undo is available until this sheet closes.") }
            // Refresh uses a fresh task: cancelling Apply cannot cancel publication of actual disk state.
            let refresh = didFinish, operations = outcome.operations
            await Task { @MainActor in await refresh(operations) }.value
        }
    }
    /// Mirrors Apply and the sheet's own Undo in the Activity Log while folder access is held.
    private func recordActivity(undo: Bool, before: BatchRenameJournal?, preview: BatchRenamePreview?, outcome: BatchRenameOutcome) {
        guard let activity, let activityWorkspaceID else { return }
        if undo {
            guard let before, let id = activityEntryID, let target = activity.entry(id) else { return }
            let left = Set(outcome.journal?.entries.map(\.id) ?? [])
            let restored = before.entries.filter { !left.contains($0.id) }.map { applied in
                let url = before.root.appendingPathComponent(applied.original)
                return ActivityItem(change: .relocated, original: before.root.appendingPathComponent(applied.renamed), result: url, stamp: ActivityStamp.read(url))
            }
            activity.recordReversal(of: target, items: restored, blocked: [], failure: outcome.failure)
            return
        }
        guard let preview else { return }
        let applied = outcome.journal?.entries ?? []
        let items = applied.map { change in
            let url = preview.root.appendingPathComponent(change.renamed)
            return ActivityItem(change: .relocated, original: preview.root.appendingPathComponent(change.original), result: url,
                                stamp: change.stamp == nil ? nil : ActivityStamp.read(url))
        }
        let requested = preview.rows.filter(\.changes).count
        let entry = activity.record(ActivityEntry(workspaceID: activityWorkspaceID, kind: .batchRename, items: items,
            requested: requested, completed: items.count, failure: outcome.failure, sourceFolder: preview.root))
        activityEntryID = entry.id
    }

    private func checkVolume() throws {
        if let root, let missing = unavailable(root) { throw FileBrowserViewModel.volumeFailure(missing, at: root) }
    }
}
