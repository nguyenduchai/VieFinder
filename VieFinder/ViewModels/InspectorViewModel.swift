import Foundation
import Observation

@MainActor
@Observable
final class InspectorViewModel {
    private let service: any MetadataProviding
    private var revision = 0
    private(set) var metadata: FileMetadata?
    private(set) var isLoading = false
    private(set) var selectionCount = 0

    init(service: any MetadataProviding = MetadataService()) { self.service = service }

    /// The view's structured task cancels on selection, pane or Workspace change.
    /// Revision checks also protect against providers that ignore cancellation.
    func inspect(_ items: [FileItem]) async {
        revision += 1
        let request = revision
        selectionCount = items.count
        metadata = items.count == 1 ? FileMetadata(sections: [FileMetadata.general(items[0])]) : nil
        isLoading = items.count == 1
        guard items.count == 1 else { return }
        defer { if request == revision { isLoading = false } }
        do {
            try await Task.sleep(for: .milliseconds(120))
            let result = try await service.metadata(for: items[0])
            guard request == revision, !Task.isCancelled else { return }
            metadata = result
        } catch is CancellationError { }
        catch {
            guard request == revision, !Task.isCancelled else { return }
            metadata?.notice = String(localized: "Unable to read metadata: \(error.localizedDescription)")
        }
    }
}
