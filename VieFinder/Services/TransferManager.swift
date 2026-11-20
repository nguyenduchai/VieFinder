import Foundation
import Observation

/// Application-owned, bounded session queue. Legacy destructive batches and
/// Evidence copies keep the exclusive gate; queued transfers share one lease.
@MainActor
@Observable
final class TransferManager {
    private(set) var tasks: [TransferTask] = []
    private(set) var isActive = false
    let maximumConcurrentTransfers: Int
    private let session: FileOperationSession
    @ObservationIgnored private var requests: [UUID: Request] = [:]
    @ObservationIgnored private var workers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var running: Set<UUID> = []
    @ObservationIgnored private var interruptionReasons: [UUID: String] = [:]
    @ObservationIgnored private var conflictOwner: UUID?
    @ObservationIgnored private var preparing = 0
    @ObservationIgnored private var waiters: [UUID: ([UUID], CheckedContinuation<Void, Never>)] = [:]

    struct Request {
        let batchID: UUID
        let operation: FileOperation
        let service: any FileOperationsProviding
        let paths: [URL]
        let monitor: TransferMonitor
        let scopes: [URL]
        let validate: @MainActor (FileOperation) throws -> Void
        let canPresent: @MainActor () -> Bool
        let conflict: @MainActor (FileConflict) async -> ConflictDecision
        let cancelConflict: @MainActor () -> Void
        let activity: @MainActor (Bool) -> Void
        let settled: @MainActor (FileOperation, FileOperationResult?) async -> Void
    }

    init(session: FileOperationSession, maximumConcurrentTransfers: Int = 2) {
        self.session = session
        self.maximumConcurrentTransfers = min(4, max(1, maximumConcurrentTransfers))
    }

    var canEnqueue: Bool { isActive || !session.isBusy }

    /// Acquire scopes before any background preparation. A scope remains owned
    /// through waiting, conflict, cancellation, commit and listing refresh.
    func enqueue(_ operations: [FileOperation], service: any FileOperationsProviding, origin: String = String(localized: "Originating pane"),
                 validate: @escaping @MainActor (FileOperation) throws -> Void = { _ in },
                 canPresent: @escaping @MainActor () -> Bool = { true },
                 conflict: @escaping @MainActor (FileConflict) async -> ConflictDecision,
                 cancelConflict: @escaping @MainActor () -> Void = {},
                 activity: @escaping @MainActor (Bool) -> Void = { _ in },
                 settled: @escaping @MainActor (FileOperation, FileOperationResult?) async -> Void = { _, _ in }) async -> [UUID] {
        guard !operations.isEmpty, operations.allSatisfy({ $0.transferDescription != nil }) else { return [] }
        if !isActive { guard session.begin() else { return [] }; isActive = true }
        preparing += 1
        var ids: [UUID] = []
        let batchID = UUID()
        for operation in operations {
            guard let (kind, directory) = operation.transferDescription, let source = operation.source else { continue }
            let scopes = ([source, directory]).filter { $0.startAccessingSecurityScopedResource() }
            let paths = await Task.detached { Self.paths(for: operation) }.value
            let id = UUID()
            let request = Request(batchID: batchID, operation: operation, service: service, paths: paths, monitor: TransferMonitor(), scopes: scopes, validate: validate,
                canPresent: canPresent, conflict: conflict, cancelConflict: cancelConflict, activity: activity,
                settled: settled)
            requests[id] = request
            tasks.append(TransferTask(id: id, operation: kind, sources: [source], destination: directory, origin: origin))
            activity(true)
            ids.append(id)
        }
        preparing -= 1
        schedule()
        return ids
    }

    func wait(for ids: [UUID]) async {
        guard ids.contains(where: { id in tasks.contains { $0.id == id && $0.isPending } }) else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiters[UUID()] = (ids, $0) }
        } onCancel: { Task { @MainActor in ids.forEach { self.cancel($0) } } }
    }

    func cancel(_ id: UUID) {
        guard let index = index(id), tasks[index].isPending, let request = requests[id] else { return }
        request.monitor.cancel()
        tasks[index].detail = String(localized: "Cancelling; waiting for safe cleanup")
        if conflictOwner == id { request.cancelConflict() }
        if let worker = workers[id] { worker.cancel() }
        else {
            running.insert(id)
            workers[id] = Task { await finish(id, result: nil, failure: nil, cancelled: true) }
        }
    }

    func canRetry(_ id: UUID) -> Bool {
        canEnqueue && tasks.contains { $0.id == id && $0.canRetry } && requests[id]?.canPresent() == true
    }

    func retry(_ id: UUID) async {
        guard canRetry(id), let old = tasks.first(where: { $0.id == id }), let request = requests[id] else { return }
        let ids = await enqueue([request.operation], service: request.service, origin: old.origin, validate: request.validate, canPresent: request.canPresent,
            conflict: request.conflict, cancelConflict: request.cancelConflict, activity: request.activity, settled: request.settled)
        if let newID = ids.first, let i = index(newID) { tasks[i].retryOf = id }
    }

    func clearCompleted() {
        let ids = Set(tasks.filter { $0.status == .completed }.map(\.id))
        tasks.removeAll { ids.contains($0.id) }
        for id in ids { requests[id] = nil }
    }

    func storageDidUnmount(_ root: URL) {
        for task in tasks where task.isPending {
            guard let request = requests[task.id], (request.operation.storageURLs + request.paths).contains(where: { storageContains(root, $0) }) else { continue }
            interruptionReasons[task.id] = String(localized: "Volume disconnected. Work stopped safely; reconnect, inspect both locations and explicitly Retry.")
            cancel(task.id)
        }
    }

    private func schedule() {
        for task in tasks where task.status == .queued && !running.contains(task.id) {
            guard running.count < maximumConcurrentTransfers, let request = requests[task.id] else { break }
            let blocked = running.contains { id in
                guard let other = requests[id] else { return false }
                return request.paths.contains { a in other.paths.contains { b in Self.overlaps(a, b) } }
            }
            guard !blocked else { continue }
            running.insert(task.id)
            if let i = index(task.id) { tasks[i].status = .running; tasks[i].startedAt = Date(); tasks[i].detail = String(localized: "Preparing") }
            workers[task.id] = Task { await execute(task.id, request) }
        }
        releaseIfIdle()
    }

    private func execute(_ id: UUID, _ request: Request) async {
        let sampler = Task { [weak self] in
            var previous: Int64 = 0
            let clock = ContinuousClock()
            var time = clock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { break }
                let now = clock.now
                let seconds = Double(time.duration(to: now).components.seconds) + Double(time.duration(to: now).components.attoseconds) / 1e18
                let value = request.monitor.snapshot()
                self?.sample(id, value, speed: seconds > 0 ? Double(max(0, value.completedBytes - previous)) / seconds : 0)
                previous = value.completedBytes; time = now
            }
        }
        var result: FileOperationResult?
        var failure: String?
        var cancelled = false
        do {
            try Task.checkCancellation()
            try request.validate(request.operation)
            result = try await request.service.perform(request.operation, choice: nil, expected: nil, progress: request.monitor.update)
            while case let .conflict(item) = result {
                let decision = try await decision(id, item, request)
                if decision.choice == .cancel {
                    for (otherID, other) in requests where otherID != id && other.batchID == request.batchID { cancel(otherID) }
                    throw CancellationError()
                }
                try Task.checkCancellation()
                try request.validate(request.operation)
                result = try await request.service.perform(request.operation, choice: decision.choice, expected: item.stamp, progress: request.monitor.update)
            }
        } catch let error as CopyVerificationFailure { result = error.committed; failure = error.localizedDescription }
        catch is CancellationError { cancelled = true }
        catch { failure = error.localizedDescription }
        sampler.cancel()
        await sampler.value
        sample(id, request.monitor.snapshot(), speed: 0)
        await finish(id, result: result, failure: failure, cancelled: cancelled)
    }

    private func decision(_ id: UUID, _ item: FileConflict, _ request: Request) async throws -> ConflictDecision {
        while conflictOwner != nil || !request.canPresent() {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        conflictOwner = id
        if let i = index(id) { tasks[i].detail = String(localized: "Waiting for conflict decision") }
        defer { conflictOwner = nil }
        return await withTaskCancellationHandler { await request.conflict(item) } onCancel: {
            Task { @MainActor in request.cancelConflict() }
        }
    }

    private func finish(_ id: UUID, result: FileOperationResult?, failure: String?, cancelled: Bool) async {
        guard let request = requests[id] else { return }
        // Do not publish terminal state/release the gate before refresh/scopes settle.
        await request.settled(request.operation, result)
        request.scopes.forEach { $0.stopAccessingSecurityScopedResource() }
        request.activity(false)
        guard let i = index(id) else { return }
        tasks[i].completedAt = Date(); tasks[i].bytesPerSecond = 0
        if case let .completed(destination, _) = result { tasks[i].actualDestination = destination }
        if let failure { tasks[i].status = .failed; tasks[i].detail = failure }
        else if cancelled { tasks[i].status = .cancelled; tasks[i].detail = interruptionReasons[id] ?? String(localized: "Cancelled; any committed item is retained") }
        else {
            tasks[i].status = .completed
            if case let .completed(destination, _) = result {
                tasks[i].actualDestination = destination
                tasks[i].detail = request.monitor.snapshot().stage == .verifying ? String(localized: "Completed; copy hash matched") : String(localized: "Completed")
            } else { tasks[i].detail = String(localized: "Skipped; destination kept") }
        }
        running.remove(id); workers[id] = nil
        for (key, waiter) in waiters where !waiter.0.contains(where: { id in tasks.contains { $0.id == id && $0.isPending } }) {
            waiters[key] = nil; waiter.1.resume()
        }
        schedule()
    }
    private func sample(_ id: UUID, _ value: TransferProgress, speed: Double) {
        guard let i = index(id) else { return }
        tasks[i].totalBytes = value.totalBytes; tasks[i].completedBytes = value.completedBytes
        tasks[i].bytesPerSecond = speed; tasks[i].stage = value.stage
        if tasks[i].detail != String(localized: "Waiting for conflict decision"), requests[id]?.monitor.isCancelled != true { tasks[i].detail = value.stage.rawValue }
    }
    private func releaseIfIdle() {
        if isActive, preparing == 0, running.isEmpty, !tasks.contains(where: \.isPending) { isActive = false; session.end() }
    }
    private func index(_ id: UUID) -> Int? { tasks.firstIndex { $0.id == id } }

    nonisolated private static func paths(for operation: FileOperation) -> [URL] {
        guard let source = operation.source, let (_, directory) = operation.transferDescription else { return [] }
        let destination = directory.appendingPathComponent(source.lastPathComponent)
        // Resolve the existing prefix for names which do not exist yet.
        return [source, destination].map { url in
            var parent = url.standardizedFileURL, suffix: [String] = []
            while parent.path != "/", !FileManager.default.fileExists(atPath: parent.path) {
                suffix.append(parent.lastPathComponent); parent.deleteLastPathComponent()
            }
            return suffix.reversed().reduce(parent.resolvingSymlinksInPath()) { $0.appendingPathComponent($1) }
        }
    }
    nonisolated private static func overlaps(_ a: URL, _ b: URL) -> Bool {
        let left = a.pathComponents.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
        let right = b.pathComponents.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
        return left.starts(with: right) || right.starts(with: left)
    }
}
