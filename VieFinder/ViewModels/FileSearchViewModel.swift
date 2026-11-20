import Foundation
import Observation

struct FileSearchForm: Equatable {
    var filename = ""
    var fileExtension = ""
    var minimumBytes = ""
    var maximumBytes = ""
    var kind: FileSearchKind = .all
    var useFrom = false
    var useThrough = false
    var fromDay = Date()
    var throughDay = Date()

    init(query: FileSearchQuery = FileSearchQuery()) {
        filename = query.filename; fileExtension = query.fileExtension; kind = query.kind
        minimumBytes = query.minimumBytes.map(String.init) ?? ""; maximumBytes = query.maximumBytes.map(String.init) ?? ""
        useFrom = query.modifiedFromDay != nil; useThrough = query.modifiedThroughDay != nil
        fromDay = query.modifiedFromDay ?? Date(); throughDay = query.modifiedThroughDay ?? Date()
    }
    func query() throws -> FileSearchQuery {
        func bytes(_ text: String) throws -> Int64? {
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return nil }
            guard text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int64(text) else { throw FileSearchFailure(String(localized: "Enter whole nonnegative byte counts, or leave the size field empty.")) }
            return value
        }
        return try FileSearchQuery(filename: filename, fileExtension: fileExtension, kind: kind,
            minimumBytes: bytes(minimumBytes), maximumBytes: bytes(maximumBytes),
            modifiedFromDay: useFrom ? fromDay : nil, modifiedThroughDay: useThrough ? throughDay : nil).normalized()
    }
}

@MainActor
@Observable
final class FileSearchViewModel {
    typealias Saver = @MainActor (SavedFileSearch) async throws -> Void
    private let service: any FileSearching
    private let workspaceRoots: [URL]
    let folderRoot: URL?
    private let unavailable: @MainActor (URL) -> URL?
    private let saveAction: Saver
    private let revealAction: @MainActor (FileSearchHit) async throws -> Void
    private var task: Task<Void, Never>?
    private var revision = UUID()
    private var cancellationRequested = false
    private var pendingSaveID: UUID?
    private(set) var snapshot: FileSearchSnapshot?
    private(set) var isBusy = false
    private(set) var isSaving = false
    private(set) var failure: String?
    private(set) var progress: FileSearchProgress?
    private(set) var message = String(localized: "Enter a filename or filters, then press Search. File contents are never read.")
    private(set) var savedID: UUID?
    var savedName = ""
    var selection: Data?
    var scope: FileSearchScope { didSet { if scope != oldValue { invalidate() } } }
    var form: FileSearchForm { didSet { if form != oldValue { invalidate() } } }
    var hits: [FileSearchHit] { snapshot?.hits ?? [] }
    var selectedHit: FileSearchHit? { hits.first { $0.id == selection } }
    var roots: [URL] { scope == .workspace ? workspaceRoots : folderRoot.map { [$0] } ?? [] }
    var canEdit: Bool { !isBusy && !isSaving }
    var validationMessage: String? { do { _ = try definition(); return nil } catch { return error.localizedDescription } }
    var canSearch: Bool { canEdit && !roots.isEmpty && validationMessage == nil }
    var canSave: Bool { canEdit && validationMessage == nil && WorkspaceArchive.validName(savedName.trimmingCharacters(in: .whitespacesAndNewlines)) }

    init(service: any FileSearching = FileSearchService(), workspaceRoots: [URL], currentFolder: URL?,
         saved: SavedFileSearch? = nil, unavailable: @escaping @MainActor (URL) -> URL? = { _ in nil },
         save: @escaping Saver, reveal: @escaping @MainActor (FileSearchHit) async throws -> Void) {
        self.service = service; self.workspaceRoots = workspaceRoots
        folderRoot = saved?.definition.scope == .folder ? saved?.definition.folderURL : currentFolder
        scope = saved?.definition.scope ?? .workspace; form = FileSearchForm(query: saved?.definition.query ?? FileSearchQuery())
        savedID = saved?.id; savedName = saved?.name ?? ""; self.unavailable = unavailable
        saveAction = save; revealAction = reveal
        if saved != nil { message = String(localized: "Saved query loaded. Press Search to read current metadata; no results were restored.") }
    }

    func search() {
        guard canSearch, let definition = try? definition() else { return }
        let roots = roots, id = UUID(); revision = id; cancellationRequested = false
        snapshot = nil; selection = nil; failure = nil; progress = nil; isBusy = true; message = String(localized: "Reading filename metadata…")
        task = Task { [self] in
            let scoped = roots.filter { $0.startAccessingSecurityScopedResource() }
            defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() }; finish() }
            do {
                for root in roots { if let missing = unavailable(root) { throw FileBrowserViewModel.volumeFailure(missing, at: root) } }
                let value = try await service.search(FileSearchRequest(roots: roots, query: definition.query)) { [weak self] value in await self?.update(value, id: id) }
                try Task.checkCancellation(); guard revision == id else { return }
                snapshot = value
                message = String(localized: "\(value.hits.count) result(s) from \(value.roots.count) folder root(s), \(value.entriesScanned) metadata entries. Recorded: ") + value.completedAt.formatted()
            } catch { if revision == id { failure = error.localizedDescription; message = String(localized: "Search incomplete. No partial results were published.") } }
        }
    }
    func save() {
        guard canSave, let definition = try? definition() else { return }
        let value = SavedFileSearch(id: savedID ?? pendingSaveID ?? UUID(), name: savedName.trimmingCharacters(in: .whitespacesAndNewlines), definition: definition)
        pendingSaveID = value.id
        isSaving = true; failure = nil
        Task { [self] in
            defer { isSaving = false }
            do { try await saveAction(value); savedID = value.id; pendingSaveID = nil; savedName = value.name; message = String(localized: "Smart Folder saved. Only the query is stored; run it explicitly for current results.") }
            catch { failure = error.localizedDescription }
        }
    }
    func showInPane() {
        guard canEdit, let hit = selectedHit else { return }
        let id = UUID(); revision = id; isBusy = true; failure = nil; cancellationRequested = false
        task = Task { [self] in
            let scoped = hit.root.startAccessingSecurityScopedResource()
            defer { if scoped { hit.root.stopAccessingSecurityScopedResource() }; finish() }
            do {
                if let missing = unavailable(hit.root) { throw FileBrowserViewModel.volumeFailure(missing, at: hit.root) }
                try await service.validate(hit); try Task.checkCancellation(); guard revision == id else { return }
                try await revealAction(hit)
            } catch { if revision == id { failure = error.localizedDescription } }
        }
    }
    func cancel() {
        guard !isSaving else { return }
        revision = UUID(); task?.cancel(); cancellationRequested = isBusy
        snapshot = nil; selection = nil; progress = nil
        message = isBusy ? String(localized: "Cancelling. Waiting for the current metadata read to settle…") : String(localized: "Cancelled. No results retained.")
    }
    func storageDidUnmount(_ volume: URL) {
        guard roots.contains(where: { storageContains(volume, $0) || storageContains($0, volume) }) else { return }
        snapshot = nil; selection = nil; progress = nil
        cancel(); failure = String(localized: "A search volume disconnected. Reconnect, then run Search explicitly.")
    }
    private func definition() throws -> FileSearchDefinition {
        let value = try FileSearchDefinition(scope: scope, folderURL: scope == .folder ? folderRoot : nil, query: form.query())
        try value.validate(); return value
    }
    private func invalidate() {
        revision = UUID(); task?.cancel(); snapshot = nil; selection = nil; progress = nil; failure = nil
        message = String(localized: "Query changed. Press Search for current results.")
    }
    private func update(_ value: FileSearchProgress, id: UUID) { if revision == id { progress = value } }
    private func finish() {
        isBusy = false; task = nil; progress = nil
        if cancellationRequested { message = String(localized: "Cancelled. No partial results were published."); cancellationRequested = false }
    }
}
