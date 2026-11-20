import AppKit
import Observation

@MainActor
@Observable
final class HashViewModel {
    private let service: any HashProviding
    private let pasteboard: NSPasteboard
    var algorithm: HashAlgorithm = .sha256
    private(set) var requestID: UUID?
    private(set) var result: FileHash?
    private(set) var progress: HashProgress?
    private(set) var message: String?
    var isRunning: Bool { requestID != nil }

    init(service: any HashProviding = HashService(), pasteboard: NSPasteboard = .general) {
        self.service = service; self.pasteboard = pasteboard
    }

    static func canHash(_ item: FileItem) -> Bool {
        !item.isDirectory && !item.isPackage && !item.isSymbolicLink && !item.metadataUnavailable && item.canReadContent
    }

    func request() {
        guard !isRunning else { return }
        result = nil; progress = nil; message = nil; requestID = UUID()
    }

    /// Owned by the view's structured task; a changed request/selection or a
    /// disappearing Inspector cancels the service, and the ID rejects late work.
    func calculate(_ item: FileItem, request: UUID) async {
        guard requestID == request else { return }
        let algorithm = algorithm
        defer { if requestID == request { requestID = nil } }
        do {
            guard Self.canHash(item) else { throw item.canReadContent ? HashFailure.regularFileRequired : HashFailure.localCopyRequired }
            let value = try await service.hash(item.url, algorithm: algorithm) { [weak self] update in
                await self?.update(update, request: request)
            }
            guard requestID == request, !Task.isCancelled else { return }
            result = value
        } catch is CancellationError {
            if requestID == request { message = String(localized: "Hash cancelled.") }
        } catch {
            guard requestID == request, !Task.isCancelled else { return }
            message = String(localized: "Unable to calculate hash: \(error.localizedDescription)")
        }
    }

    func cancel() {
        requestID = nil; result = nil; progress = nil; message = String(localized: "Hash cancelled.")
    }

    func copyHash() {
        guard let result, !isRunning else { return }
        pasteboard.clearContents()
        message = pasteboard.setString(result.hex, forType: .string) ? String(localized: "Hash copied.") : String(localized: "Unable to copy hash. Try again.")
    }

    private func update(_ value: HashProgress, request: UUID) {
        guard requestID == request else { return }
        progress = value
    }
}
