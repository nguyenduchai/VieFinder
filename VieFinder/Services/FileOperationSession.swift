import Observation

/// Exclusive admission for legacy mutations/Evidence work or one collective queue lease.
/// TransferManager owns queued work and bounded concurrency; this gate stores no requests.
@MainActor
@Observable
final class FileOperationSession {
    private(set) var isBusy = false

    func begin() -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        return true
    }

    func end() { isBusy = false }
}
