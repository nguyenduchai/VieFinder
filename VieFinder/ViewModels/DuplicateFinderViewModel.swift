import Foundation
import Observation

@MainActor
@Observable
final class DuplicateFinderViewModel {
    private let service: any DuplicateFinding
    private let access: any FolderAccessProviding
    private let initialFolder: URL?
    private let unavailable: @MainActor (URL) -> URL?
    private var request = UUID()
    private var task: Task<Void, Never>?
    private(set) var root: URL?
    private(set) var result: DuplicateScan?
    private(set) var rows: [DuplicateReviewRow] = []
    private(set) var isBusy = false
    private(set) var isChoosing = false
    private(set) var progress: DuplicateScanProgress?
    private(set) var failure: String?
    private(set) var message = String(localized: "Choose a folder. Candidates use name and size without reading contents; Exact reads SHA-256 only when you start.")
    var selection: Set<Data> = []
    var mode: DuplicateDetectionMode = .candidates {
        didSet {
            if mode != oldValue { cancel(); clear(); message = String(localized: "Mode changed. Start an explicit scan.") }
        }
    }
    var canFind: Bool { root != nil && !isBusy && !isChoosing }

    init(service: any DuplicateFinding = DuplicateFinderService(), access: any FolderAccessProviding,
         initialFolder: URL? = nil, unavailable: @escaping @MainActor (URL) -> URL? = { _ in nil }) {
        self.service = service; self.access = access; self.initialFolder = initialFolder; self.unavailable = unavailable
    }
    func choose() async {
        guard !isBusy, !isChoosing else { return }
        isChoosing = true; defer { isChoosing = false }
        guard let url = await access.chooseFolder(startingAt: root ?? initialFolder) else { return }
        setRoot(url)
    }
    func setRoot(_ url: URL) {
        guard !isBusy else { return }
        request = UUID(); root = url; clear(); message = String(localized: "Ready. Choose a mode and start the scan.")
    }
    func find() {
        guard canFind, let root else { return }
        request = UUID(); let id = request, mode = mode, service = service
        clear(); isBusy = true; message = mode == .candidates ? String(localized: "Reading candidate metadata…") : String(localized: "Exact SHA-256 scan requested…")
        task = Task { [self] in
            let scoped = root.startAccessingSecurityScopedResource()
            defer { if scoped { root.stopAccessingSecurityScopedResource() }; finish(id) }
            do {
                if let missing = unavailable(root) { throw FileBrowserViewModel.volumeFailure(missing, at: root) }
                let value = try await service.find(in: root, mode: mode) { [weak self] value in await self?.update(value, id: id) }
                try Task.checkCancellation()
                guard request == id else { return }
                result = value; rows = value.rows; selection = []
                message = value.mode == .candidates
                    ? String(localized: "Candidate groups: \(value.groups.count). Equal names and sizes do not establish equal contents.")
                    : String(localized: "SHA-256 groups: \(value.groups.count) at the recorded time. Review files manually; no files were selected automatically.")
            } catch {
                guard request == id else { return }
                failure = error.localizedDescription; message = String(localized: "Scan incomplete. No partial duplicate result was published.")
            }
        }
    }
    func cancel() {
        request = UUID(); task?.cancel(); task = nil; isBusy = false; progress = nil
        message = String(localized: "Cancelled. No partial duplicate result was published.")
    }
    func storageDidUnmount(_ volume: URL) {
        guard let root, storageContains(volume, root) || storageContains(root, volume) else { return }
        cancel(); clear(); failure = String(localized: "The scan volume disconnected. Reconnect and start a new scan explicitly.")
    }
    private func clear() { result = nil; rows = []; selection = []; progress = nil; failure = nil }
    private func update(_ value: DuplicateScanProgress, id: UUID) { if request == id { progress = value } }
    private func finish(_ id: UUID) { if request == id { task = nil; isBusy = false; progress = nil } }
}
