import Foundation
import Observation

@MainActor
@Observable
final class OCRViewModel {
    let workspaceID: UUID
    let inputs: [URL]
    private let service: any OCRRecognizing
    private let index: any OCRIndexing
    private let unavailable: @MainActor (URL) -> URL?
    private let reveal: @MainActor (OCRSource) async throws -> Void
    private var worker: Task<Void, Never>?
    private var action: Task<Void, Never>?
    private var currentID: UUID?
    private var searchRevision = UUID()
    private var runningQueue = false
    private(set) var jobs: [OCRJob] = []
    private(set) var documents: [OCRDocumentSummary] = []
    private(set) var languages: [String] = []
    private(set) var isLoading = false
    private(set) var isSearching = false
    private(set) var isClearing = false
    private(set) var failure: String?
    private(set) var message = String(localized: "Queue selected PDF/image documents, then press Start OCR. Nothing runs automatically.")
    private(set) var result: OCRSearchResult?
    private(set) var pageText: String?
    var language = ""
    var selection: String? { didSet { if selection != oldValue { pageText = nil } } }
    var query = "" { didSet { if query != oldValue { invalidateSearch(); message = String(localized: "Query changed. Press Search Index for current matches.") } } }
    var confirmClear = false
    var isBusy: Bool { worker != nil || isLoading || isSearching || isClearing }
    var hasQueued: Bool { jobs.contains { $0.state == .queued } }
    var selectedHit: OCRSearchHit? { result?.hits.first { $0.id == selection } }
    var canQueue: Bool { !isLoading && !isSearching && !isClearing && (1...100).contains(inputs.count) && jobs.count + inputs.count <= 1_000 }

    init(workspaceID: UUID, inputs: [URL], service: any OCRRecognizing = OCRService(), index: any OCRIndexing,
         unavailable: @escaping @MainActor (URL) -> URL? = { _ in nil },
         reveal: @escaping @MainActor (OCRSource) async throws -> Void = { _ in }) {
        self.workspaceID = workspaceID; self.inputs = inputs; self.service = service; self.index = index
        self.unavailable = unavailable; self.reveal = reveal
    }
    func load() async {
        guard !isBusy else { return }
        isLoading = true; defer { isLoading = false }
        do { languages = try await service.supportedLanguages(); documents = try await index.documents(in: workspaceID); failure = nil }
        catch { failure = error.localizedDescription }
    }
    func enqueue() {
        guard canQueue else { return }
        for url in inputs where !jobs.contains(where: { $0.url == url && !$0.state.isTerminal }) {
            jobs.append(OCRJob(url: url, language: language))
        }
        message = String(localized: "Documents queued. Press Start OCR; the queue is session-only.")
    }
    func start() {
        guard !isBusy, hasQueued else { return }
        runningQueue = true; failure = nil; invalidateSearch(); next()
    }
    func cancel(_ id: UUID) {
        guard let position = jobs.firstIndex(where: { $0.id == id }) else { return }
        if jobs[position].state == .queued { jobs[position].state = .cancelled; jobs[position].detail = String(localized: "Cancelled before OCR.") }
        else if id == currentID { jobs[position].state = .cancelling; jobs[position].detail = String(localized: "Waiting for the current framework call and index write to settle…"); worker?.cancel() }
    }
    func cancelAll() {
        runningQueue = false
        for job in jobs where !job.state.isTerminal { cancel(job.id) }
        action?.cancel(); invalidateSearch()
    }
    func retry(_ id: UUID) {
        guard !isBusy, let position = jobs.firstIndex(where: { $0.id == id }),
              jobs[position].state == .failed || jobs[position].state == .cancelled else { return }
        jobs[position].state = .queued; jobs[position].progress = nil; jobs[position].detail = String(localized: "Retry queued. Press Start OCR for fresh source checks.")
    }
    func clearFinished() { jobs.removeAll { $0.state.isTerminal } }
    func search() {
        guard !isBusy, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let id = UUID(), text = query; searchRevision = id; isSearching = true; failure = nil; result = nil; selection = nil; pageText = nil
        action = Task { [self] in
            defer { isSearching = false; action = nil }
            do {
                let value = try await index.search(text, in: workspaceID)
                try Task.checkCancellation(); guard searchRevision == id else { return }
                result = value
                message = String(localized: "\(value.hits.count) of \(value.totalMatches) matching page(s) shown; \(value.searchedDocuments) document(s) checked. \(value.skippedDocuments) changed/unavailable document(s) excluded; reindex them explicitly.")
            } catch { if searchRevision == id { failure = error.localizedDescription } }
        }
    }
    func readPage() {
        guard !isBusy, let hit = selectedHit else { return }
        isSearching = true; failure = nil
        let id = searchRevision
        action = Task { [self] in
            defer { isSearching = false; action = nil }
            do {
                let value = try await index.pageText(hit, in: workspaceID)
                try Task.checkCancellation()
                if searchRevision == id && selectedHit?.id == hit.id { pageText = value }
            } catch { if searchRevision == id { failure = error.localizedDescription } }
        }
    }
    func showInPane() {
        guard !isBusy, let hit = selectedHit else { return }
        isSearching = true; failure = nil
        let id = searchRevision
        action = Task { [self] in
            defer { isSearching = false; action = nil }
            let scoped = hit.source.url.deletingLastPathComponent().startAccessingSecurityScopedResource()
            defer { if scoped { hit.source.url.deletingLastPathComponent().stopAccessingSecurityScopedResource() } }
            do {
                if let volume = unavailable(hit.source.url) { throw FileBrowserViewModel.volumeFailure(volume, at: hit.source.url) }
                try await service.validate(hit.source); try Task.checkCancellation()
                guard searchRevision == id else { return }
                try await reveal(hit.source)
            } catch { if searchRevision == id { failure = error.localizedDescription } }
        }
    }
    func clearIndex() {
        guard !isBusy else { return }
        confirmClear = false; isClearing = true; failure = nil; invalidateSearch()
        action = Task { [self] in
            defer { isClearing = false; action = nil }
            do { try await index.clear(workspaceID); documents = []; message = String(localized: "Local OCR index cleared. Source documents were kept.") }
            catch { failure = error.localizedDescription }
        }
    }
    func storageDidUnmount(_ volume: URL) {
        guard inputs.contains(where: { storageContains(volume, $0) }) || jobs.contains(where: { storageContains(volume, $0.url) }) ||
              documents.contains(where: { storageContains(volume, $0.source.url) }) else { return }
        for job in jobs where !job.state.isTerminal && storageContains(volume, job.url) { cancel(job.id) }
        action?.cancel(); invalidateSearch(); failure = String(localized: "A volume disconnected. Affected OCR tasks/results were cancelled; reconnect and retry explicitly.")
    }
    private func invalidateSearch() {
        searchRevision = UUID(); result = nil; selection = nil; pageText = nil
        if isSearching { action?.cancel() }
    }
    private func next() {
        guard runningQueue, worker == nil, let position = jobs.firstIndex(where: { $0.state == .queued }) else {
            if worker == nil {
                runningQueue = false
                let indexed = jobs.filter { $0.state == .completed }.count
                let failed = jobs.filter { $0.state == .failed }.count
                let cancelled = jobs.filter { $0.state == .cancelled }.count
                message = String(localized: "Queue settled: \(indexed) indexed, \(failed) failed, \(cancelled) cancelled. Search Index explicitly for current matches.")
            }
            return
        }
        let job = jobs[position]; currentID = job.id; jobs[position].state = .running
        worker = Task(priority: .utility) { [self] in
            let root = job.url.deletingLastPathComponent(), scoped = root.startAccessingSecurityScopedResource()
            defer {
                if scoped { root.stopAccessingSecurityScopedResource() }
                worker = nil; currentID = nil; next()
            }
            do {
                if let volume = unavailable(job.url) { throw FileBrowserViewModel.volumeFailure(volume, at: job.url) }
                let document = try await service.recognize(job.url, workspaceID: workspaceID, language: job.language) { [weak self] value in
                    await self?.update(job.id, value)
                }
                try Task.checkCancellation()
                guard document.workspaceID == workspaceID, Data(document.source.url.path.utf8) == Data(job.url.standardizedFileURL.path.utf8) else { throw OCRFailure(String(localized: "The OCR provider returned a different source or Workspace.")) }
                try await index.save(document, in: workspaceID)
                // A committed private index stays Indexed if cancellation arrived
                // too late to interrupt its atomic write.
                finish(job.id, state: .completed, detail: String(localized: "\(document.pages.count) page(s) indexed at ") + document.recognizedAt.formatted())
                do { documents = try await index.documents(in: workspaceID) }
                catch is CancellationError {} // The complete record already committed.
                catch { failure = String(localized: "The document was indexed, but the index list could not refresh: ") + error.localizedDescription }
            } catch is CancellationError { finish(job.id, state: .cancelled, detail: String(localized: "Cancelled. No partial document index was published.")) }
            catch { finish(job.id, state: .failed, detail: error.localizedDescription) }
        }
    }
    private func update(_ id: UUID, _ progress: OCRProgress) {
        if let position = jobs.firstIndex(where: { $0.id == id }), jobs[position].state == .running { jobs[position].progress = progress; jobs[position].detail = String(localized: "Page \(progress.page)/\(progress.totalPages), \(progress.completedPages) complete") }
    }
    private func finish(_ id: UUID, state: OCRJobState, detail: String) {
        if let position = jobs.firstIndex(where: { $0.id == id }) { jobs[position].state = state; jobs[position].detail = detail }
    }
}
