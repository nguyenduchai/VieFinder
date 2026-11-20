import Foundation

enum TransferStatus: String, Sendable {
    case queued, running, paused, completed, failed, cancelled
    var title: String {
        switch self {
        case .queued: String(localized: "Queued")
        case .running: String(localized: "Running")
        case .paused: String(localized: "Paused")
        case .completed: String(localized: "Completed")
        case .failed: String(localized: "Failed")
        case .cancelled: String(localized: "Cancelled")
        }
    }
}
enum TransferOperation: String, Sendable { case copy = "Copy", move = "Move", duplicate = "Duplicate" }
enum TransferStage: String, Sendable { case preparing = "Preparing", copying = "Copying", committing = "Committing", verifying = "Verifying copy hash" }

struct TransferProgress: Sendable {
    var totalBytes: Int64?
    var completedBytes: Int64 = 0
    var stage: TransferStage = .preparing
}

typealias TransferProgressHandler = @Sendable (TransferProgress) -> Void

/// Session-only history. Byte counts describe data forks, not metadata or disk allocation.
struct TransferTask: Identifiable, Sendable {
    let id: UUID
    let operation: TransferOperation
    let sources: [URL]
    let destination: URL
    var origin = String(localized: "Originating pane")
    var totalBytes: Int64?
    var completedBytes: Int64 = 0
    var status: TransferStatus = .queued
    var startedAt: Date?
    var completedAt: Date?
    var bytesPerSecond: Double = 0
    var stage: TransferStage = .preparing
    var detail = String(localized: "Waiting for an available slot")
    var actualDestination: URL?
    var retryOf: UUID?

    var isPending: Bool { status == .queued || status == .running || status == .paused }
    var canRetry: Bool { status == .failed || status == .cancelled }
}

extension FileOperation {
    var transferDescription: (TransferOperation, URL)? {
        switch self {
        case let .copy(_, to): (.copy, to)
        case let .move(_, to): (.move, to)
        case let .duplicate(source): (.duplicate, source.deletingLastPathComponent())
        default: nil
        }
    }
}

/// A synchronous C callback writes a bounded snapshot; the UI samples it at 10 Hz.
/// The lock protects every field, including cancellation, across executor threads.
final class TransferMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var value = TransferProgress()
    private var cancelled = false
    func update(_ progress: TransferProgress) { lock.withLock { value = progress } }
    func snapshot() -> TransferProgress { lock.withLock { value } }
    func cancel() { lock.withLock { cancelled = true } }
    var isCancelled: Bool { lock.withLock { cancelled } }
}
