import Foundation
import Observation

@MainActor
@Observable
final class FileShelfViewModel {
    private let service: any FileShelfChecking
    private(set) var entries: [FileShelfEntry] = []
    private(set) var isBusy = false
    private(set) var failure: String?
    var selection: Set<Data> = []
    var selectedEntries: [FileShelfEntry] {
        selection.isEmpty ? entries : entries.filter { selection.contains($0.id) }
    }
    init(service: any FileShelfChecking = FileShelfService()) { self.service = service }

    func collect(_ urls: [URL]) async {
        guard !isBusy, !urls.isEmpty else { return }
        isBusy = true; failure = nil
        defer { isBusy = false }
        do {
            let captured = try await service.capture(urls)
            try Task.checkCancellation()
            let existing = Set(entries.map(\.id)), additions = captured.filter { !existing.contains($0.id) }
            guard entries.count + additions.count <= 1_000 else { throw FileShelfFailure(String(localized: "The File Shelf is limited to 1,000 references. Remove some before collecting more.")) }
            entries += additions
        } catch { failure = error.localizedDescription }
    }
    func removeSelection() {
        guard !isBusy else { return }
        let ids = Set(selectedEntries.map(\.id))
        entries.removeAll { ids.contains($0.id) }; selection.subtract(ids); failure = nil
    }
    func clear() { guard !isBusy else { return }; entries = []; selection = []; failure = nil }
}
