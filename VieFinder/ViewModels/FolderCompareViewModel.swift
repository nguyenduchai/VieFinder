import Foundation
import Observation

@MainActor
@Observable
final class FolderCompareViewModel {
    private let service: any FolderComparing
    private let access: any FolderAccessProviding
    private let unavailable: @MainActor (URL) -> URL?
    private let initialFolder: URL?
    private var request = UUID()
    private var task: Task<Void, Never>?
    private(set) var leftRoot: URL?
    private(set) var rightRoot: URL?
    private(set) var comparison: FolderComparison?
    private(set) var isBusy = false
    private(set) var isChoosing = false
    private(set) var message = String(localized: "Choose two folders, then compare metadata. No contents are read until you request SHA-256.")
    private(set) var failure: String?
    private(set) var progress: FolderCompareProgress?
    var selection: Set<Data> = []
    var filter: FolderCompareStatus? { didSet { selection = [] } }
    var rows: [FolderCompareRow] { comparison?.rows ?? [] }
    var visibleRows: [FolderCompareRow] { rows.filter { filter == nil || $0.status == filter } }
    var canCompare: Bool { !isBusy && !isChoosing && leftRoot != nil && rightRoot != nil }
    var selectedHashRows: [FolderCompareRow] { rows.filter { selection.contains($0.id) && $0.canHash } }
    var differenceHashRows: [FolderCompareRow] { rows.filter { $0.status == .different && $0.canHash } }

    init(service: any FolderComparing = FolderCompareService(), access: any FolderAccessProviding,
         initialFolder: URL? = nil, unavailable: @escaping @MainActor (URL) -> URL? = { _ in nil }) {
        self.service = service; self.access = access; self.initialFolder = initialFolder; self.unavailable = unavailable
    }
    func choose(left: Bool) async {
        guard !isBusy, !isChoosing else { return }
        isChoosing = true
        defer { isChoosing = false }
        guard let url = await access.chooseFolder(startingAt: (left ? leftRoot : rightRoot) ?? initialFolder) else { return }
        setRoot(url, left: left)
    }
    func setRoot(_ url: URL, left: Bool) {
        guard !isBusy else { return }
        request = UUID()
        if left { leftRoot = url } else { rightRoot = url }
        comparison = nil; selection = []; failure = nil; progress = nil
        message = String(localized: "Ready to compare metadata.")
    }
    func compare() {
        guard canCompare, let leftRoot, let rightRoot else { return }
        let id = begin(String(localized: "Reading folder metadata…"))
        let service = service
        task = Task { [self] in
            let scopes = [leftRoot, rightRoot].filter { $0.startAccessingSecurityScopedResource() }
            defer { scopes.forEach { $0.stopAccessingSecurityScopedResource() }; finish(id) }
            do {
                try checkAvailability()
                let result = try await service.compare(leftRoot, rightRoot) { [weak self] value in await self?.update(value, id: id) }
                try Task.checkCancellation()
                guard request == id else { return }
                comparison = result; selection = []; message = String(localized: "\(result.rows.count) entries compared by metadata. Same does not establish equal content.")
            } catch { publish(error, id: id) }
        }
    }
    func hash(differences: Bool) {
        guard !isBusy, !isChoosing, let snapshot = comparison else { return }
        let candidates = differences ? differenceHashRows : selectedHashRows
        guard !candidates.isEmpty else { return }
        let id = begin(String(localized: "Calculating requested SHA-256 pairs…"))
        let service = service
        task = Task { [self] in
            let scopes = [snapshot.leftRoot, snapshot.rightRoot].filter { $0.startAccessingSecurityScopedResource() }
            defer { scopes.forEach { $0.stopAccessingSecurityScopedResource() }; finish(id) }
            var completed = 0
            for row in candidates {
                do {
                    try Task.checkCancellation(); try checkAvailability()
                    let value = try await service.hash(row, in: snapshot) { [weak self] value in await self?.update(value, id: id) }
                    try Task.checkCancellation()
                    guard request == id else { return }
                    if let index = comparison?.rows.firstIndex(where: { $0.id == row.id }) { comparison?.rows[index] = value }
                    completed += 1
                } catch is CancellationError { return }
                catch {
                    guard request == id else { return }
                    if let index = comparison?.rows.firstIndex(where: { $0.id == row.id }) {
                        comparison?.rows[index].status = .unavailable
                        comparison?.rows[index].detail = error.localizedDescription
                        comparison?.rows[index].leftSHA256 = nil; comparison?.rows[index].rightSHA256 = nil; comparison?.rows[index].hashedAt = nil
                    }
                }
            }
            if request == id { message = String(localized: "\(completed) SHA-256 pairs completed. Review unavailable rows. Results describe the recorded time.") }
        }
    }
    func cancel() {
        request = UUID(); task?.cancel(); task = nil; isBusy = false; progress = nil
        message = String(localized: "Cancelled. Completed results remain historical; unfinished pairs are not hash-verified.")
    }
    func storageDidUnmount(_ root: URL) {
        if [leftRoot, rightRoot].compactMap({ $0 }).contains(where: { storageContains(root, $0) }) {
            cancel(); comparison = nil; selection = []
            failure = String(localized: "A comparison volume disconnected. Reconnect and run Compare Metadata explicitly.")
        }
    }
    private func begin(_ message: String) -> UUID {
        request = UUID(); isBusy = true; failure = nil; progress = nil; self.message = message
        return request
    }
    private func finish(_ id: UUID) { if request == id { isBusy = false; progress = nil; task = nil } }
    private func update(_ value: FolderCompareProgress, id: UUID) { if request == id { progress = value } }
    private func publish(_ error: any Error, id: UUID) {
        if request == id { failure = error.localizedDescription; comparison = nil; message = String(localized: "Comparison incomplete. No partial snapshot is reported as a match.") }
    }
    private func checkAvailability() throws {
        if let url = [leftRoot, rightRoot].compactMap({ $0 }).compactMap(unavailable).first {
            throw FileBrowserViewModel.volumeFailure(url, at: url)
        }
    }
}
