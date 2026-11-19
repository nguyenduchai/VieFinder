import AppKit
import Darwin
import Foundation
import Testing
@testable import CaseFinder

struct TransferCopyTests {
    @Test func streamedFileCountsActualBytesPreservesMetadataAndCleansStage() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let source = try f.file("vector.bin", megabytes: 16)
        let before = try FileManager.default.attributesOfItem(atPath: source.path)
        let monitor = TransferMonitor()
        let result = try await f.service.perform(.copy(source, to: f.destination), choice: nil, expected: nil, progress: monitor.update)
        guard case let .completed(destination, _) = result else { Issue.record("Missing destination"); return }
        let target = try #require(destination)
        let measuredTotal = try #require(monitor.snapshot().totalBytes)
        #expect(measuredTotal == Int64(16 * 1024 * 1024))
        #expect(monitor.snapshot().completedBytes == 16 * 1024 * 1024)
        let hashing = HashService()
        let original = try await hashing.hash(source, algorithm: .sha256, progress: { _ in })
        let copy = try await hashing.hash(target, algorithm: .sha256, progress: { _ in })
        #expect(original.hex == copy.hex)
        let after = try FileManager.default.attributesOfItem(atPath: source.path)
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        #expect(before[.systemFileNumber] as? NSNumber == after[.systemFileNumber] as? NSNumber)
        #expect(try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int == 0o640)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path) == ["vector.bin"])
    }

    @Test func recursiveTotalsIncludeHiddenFilesEmptyFilesAndLinksWithoutFollowingLinks() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let folder = f.root.appendingPathComponent("Tree")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Nested"), withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: folder.appendingPathComponent(".hidden"))
        try Data("other".utf8).write(to: folder.appendingPathComponent("Nested/file"))
        try Data().write(to: folder.appendingPathComponent("empty"))
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("link").path, withDestinationPath: "../missing")
        let monitor = TransferMonitor()
        _ = try await f.service.perform(.copy(folder, to: f.destination), choice: nil, expected: nil, progress: monitor.update)
        #expect(monitor.snapshot().totalBytes == 8)
        #expect(monitor.snapshot().completedBytes == 8)
        let target = f.destination.appendingPathComponent("Tree")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: target.appendingPathComponent("link").path) == "../missing")
        #expect(try Data(contentsOf: target.appendingPathComponent(".hidden")) == Data("abc".utf8))
    }

    @Test func cancellationInsideRealCopyLeavesSourceAndDestinationUntouched() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let source = try f.file("large.bin", megabytes: 32)
        let monitor = TransferMonitor(), cancel = TransferMonitor()
        let service = f.service
        let worker = Task {
            try await service.perform(.copy(source, to: f.destination), choice: nil, expected: nil, progress: { value in
                monitor.update(value)
                if value.completedBytes > 0 { cancel.cancel() }
                // Force cancellation at a real callback, independent of machine speed.
                if cancel.isCancelled { withUnsafeCurrentTask { $0?.cancel() } }
            })
        }
        await #expect(throws: CancellationError.self) { try await worker.value }
        #expect(monitor.snapshot().completedBytes > 0)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).isEmpty)
    }

    @Test func streamedReplacementRollbackAndEvidenceCommitGuardRetainOriginals() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let source = try f.file("file", megabytes: 1)
        let target = f.destination.appendingPathComponent("file")
        try Data("old".utf8).write(to: target)
        let service = FileOperationsService(trash: { _ in throw CocoaError(.fileWriteNoPermission) })
        guard case let .conflict(item) = try await service.perform(.copy(source, to: f.destination)) else { Issue.record("Missing conflict"); return }
        await #expect(throws: (any Error).self) {
            try await service.perform(.copy(source, to: f.destination), choice: .replace, expected: item.stamp, progress: { _ in })
        }
        #expect(try Data(contentsOf: target) == Data("old".utf8))
        let protection = await EvidenceProtection()
        let guardService = EvidenceAccessGuard(protection: protection)
        await protection.replace([try await guardService.makeSource(f.destination)])
        let guarded = FileOperationsService(authorize: { try await guardService.authorize($0, destination: $1) })
        await #expect(throws: (any Error).self) {
            try await guarded.perform(.copy(source, to: f.destination), choice: .keepBoth, expected: nil, progress: { _ in })
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path) == ["file"])
    }
}

@MainActor
struct TransferQueueTests {
    @Test func independentJobsRunConcurrentlyBoundedAndKeepUIExecutorAvailable() async throws {
        let session = FileOperationSession(), service = HoldingTransfers()
        let queue = TransferManager(session: session)
        let ids = await queue.enqueue(operations(3), service: service, conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) })
        await until { await service.started == 2 }
        #expect(queue.tasks.filter { $0.status == .running }.count == 2)
        #expect(queue.tasks.filter { $0.status == .queued }.count == 1)
        #expect(session.isBusy && queue.isActive)
        #expect(!session.begin())
        await service.release()
        await queue.wait(for: ids)
        #expect(await service.maximum == 2)
        #expect(queue.tasks.allSatisfy { $0.status == .completed && $0.startedAt != nil && $0.completedAt != nil })
        #expect(!session.isBusy && !queue.isActive)
        queue.clearCompleted(); #expect(queue.tasks.isEmpty)
    }

    @Test func overlappingPathsSerializeButDisjointDestinationNamesDoNot() async throws {
        let session = FileOperationSession(), service = HoldingTransfers()
        let queue = TransferManager(session: session)
        let same = operations(1)[0]
        let ids = await queue.enqueue([same, same], service: service, conflict: { _ in ConflictDecision(choice: .skip, applyToAll: false) })
        await until { await service.started == 1 }
        #expect(queue.tasks.filter { $0.status == .queued }.count == 1)
        await service.release(); await queue.wait(for: ids)
        #expect(await service.maximum == 1)
    }

    @Test func queuedCancellationNeverCallsWorkerAndRetryCreatesFreshAttempt() async throws {
        let session = FileOperationSession(), service = HoldingTransfers()
        let queue = TransferManager(session: session, maximumConcurrentTransfers: 1)
        let ids = await queue.enqueue(operations(2), service: service, conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) })
        await until { await service.started == 1 }
        queue.cancel(ids[1]); await queue.wait(for: [ids[1]])
        #expect(queue.tasks[1].status == .cancelled)
        #expect(await service.started == 1)
        await service.release(); await queue.wait(for: ids)
        await queue.retry(ids[1]); await queue.wait(for: [try #require(queue.tasks.last?.id)])
        #expect(queue.tasks.last?.retryOf == ids[1])
        #expect(queue.tasks.last?.status == .completed)
        #expect(await service.started == 2)
    }

    @Test func runningCancellationKeepsGateUntilWorkerSettlesAndUnmountCancelsPending() async throws {
        let session = FileOperationSession(), service = HoldingTransfers()
        let queue = TransferManager(session: session, maximumConcurrentTransfers: 1)
        let ids = await queue.enqueue(operations(2), service: service, conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) })
        await until { await service.started == 1 }
        queue.storageDidUnmount(URL(fileURLWithPath: "/synthetic/source"))
        #expect(session.isBusy)
        await service.release(); await queue.wait(for: ids)
        #expect(queue.tasks.allSatisfy { $0.status == .cancelled })
        #expect(!session.isBusy)
    }

    @Test func failureRetryRevalidatesAndClearCompletedPreservesFailures() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("missing")
        let session = FileOperationSession(), queue = TransferManager(session: session)
        var validationCount = 0
        let ids = await queue.enqueue([.copy(source, to: f.destination)], service: f.service,
            validate: { _ in validationCount += 1 }, conflict: { _ in ConflictDecision(choice: .keepBoth, applyToAll: false) })
        await queue.wait(for: ids)
        #expect(queue.tasks[0].status == .failed)
        try Data("retry".utf8).write(to: source)
        await queue.retry(ids[0]); let retry = try #require(queue.tasks.last?.id)
        await queue.wait(for: [retry])
        #expect(queue.tasks.last?.status == .completed)
        #expect(validationCount == 2)
        #expect(try Data(contentsOf: f.destination.appendingPathComponent("missing")) == Data("retry".utf8))
        queue.clearCompleted(); #expect(queue.tasks.count == 1 && queue.tasks[0].status == .failed)
    }

    @Test func realMultipleFileQueuePublishesExactBytesAndRefreshesBeforeCompletion() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let a = try f.file("A", megabytes: 8), b = try f.file("B", megabytes: 8)
        let session = FileOperationSession(), queue = TransferManager(session: session)
        var refreshed = 0
        let ids = await queue.enqueue([.copy(a, to: f.destination), .copy(b, to: f.destination)], service: f.service,
            conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, settled: { _, _ in
                #expect(session.isBusy); refreshed += 1
            })
        await queue.wait(for: ids)
        #expect(refreshed == 2)
        #expect(queue.tasks.allSatisfy { $0.status == .completed && $0.completedBytes == 8 * 1024 * 1024 && $0.totalBytes == $0.completedBytes })
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).sorted() == ["A", "B"])
    }

    @Test func otherPaneCanEnqueueWhileLegacyMutationsStayExcluded() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let sourceA = try f.file("A", megabytes: 1), sourceB = try f.file("B", megabytes: 1)
        let session = FileOperationSession(), queue = TransferManager(session: session), service = HoldingTransfers()
        let access = TransferAccess()
        let firstBrowser = FileBrowserViewModel(files: FileSystemService(), access: access, opener: FileOpeningService())
        let secondBrowser = FileBrowserViewModel(files: FileSystemService(), access: access, opener: FileOpeningService())
        await firstBrowser.navigate(to: f.root); await secondBrowser.navigate(to: f.root)
        let clipboard = FileClipboardService(pasteboard: .withUniqueName())
        let first = FileOperationsViewModel(browser: firstBrowser, service: service, access: access, clipboard: clipboard, session: session, transfers: queue)
        let second = FileOperationsViewModel(browser: secondBrowser, service: service, access: access, clipboard: clipboard, session: session, transfers: queue)
        let one = Task { await first.run([.copy(sourceA, to: f.destination)]) }
        await until { await service.started == 1 }
        #expect(first.navigationLocked)
        #expect(second.canTransfer && !second.isAvailable)
        secondBrowser.selection = [sourceB]
        #expect(second.canDuplicateSelection)
        await second.run([.newFolder(f.destination, name: "Blocked")])
        #expect(await service.started == 1)
        let two = Task { await second.run([.copy(sourceB, to: f.destination)]) }
        await until { await service.started == 2 }
        #expect(first.navigationLocked && second.navigationLocked)
        await service.release(); await one.value; await two.value
        #expect(!first.navigationLocked && !second.navigationLocked && !session.isBusy)
    }

    @Test func policyAndEvidenceAreCheckedAgainForRetry() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let source = try f.file("file", megabytes: 1)
        let protection = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: protection)
        protection.replace([try await guardService.makeSource(f.destination)])
        let base = FileOperationsService(authorize: { try await guardService.authorize($0, destination: $1) })
        let policy = StoragePolicyService(service: base, policy: .localOnly, classify: { _ in .otherCloud })
        let session = FileOperationSession(), queue = TransferManager(session: session)
        let ids = await queue.enqueue([.copy(source, to: f.destination)], service: policy, conflict: { _ in ConflictDecision(choice: .keepBoth, applyToAll: false) })
        await queue.wait(for: ids)
        #expect(queue.tasks[0].status == .failed)
        await policy.setPolicy(.unrestricted)
        await queue.retry(ids[0]); let retry = try #require(queue.tasks.last?.id); await queue.wait(for: [retry])
        #expect(queue.tasks.last?.status == .failed)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).isEmpty)
        protection.replace([])
        await queue.retry(retry); await queue.wait(for: [try #require(queue.tasks.last?.id)])
        #expect(queue.tasks.last?.status == .completed)
    }

    @Test func queueVisibilityRoundTripsPerWorkspaceAndOlderArchivesDefaultHidden() throws {
        var first = Workspace(name: "First")
        first.transferQueueVisible = true
        let second = Workspace(name: "Second")
        let archive = WorkspaceArchive(version: 3, workspaces: [first, second], activeWorkspaceID: first.id)
        let data = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(WorkspaceArchive.self, from: data)
        try decoded.validate()
        #expect(decoded.workspaces[0].transferQueueVisible && !decoded.workspaces[1].transferQueueVisible)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var workspaces = try #require(json["workspaces"] as? [[String: Any]])
        workspaces[0]["transferQueueVisible"] = nil; json["workspaces"] = workspaces
        let old = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!old.workspaces[0].transferQueueVisible)
        workspaces[0]["transferQueueVisible"] = "invalid"; json["workspaces"] = workspaces
        #expect(throws: (any Error).self) { try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json)) }
    }

    @Test func retryRequiresVisibleOriginAndCannotOrphanAConflict() async throws {
        let f = try TransferFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("missing")
        let session = FileOperationSession(), queue = TransferManager(session: session)
        let context = TransferTestContext()
        let ids = await queue.enqueue([.copy(source, to: f.destination)], service: f.service,
            canPresent: { context.available }, conflict: { _ in ConflictDecision(choice: .keepBoth, applyToAll: false) })
        await queue.wait(for: ids)
        context.available = false
        #expect(!queue.canRetry(ids[0]))
        await queue.retry(ids[0])
        #expect(queue.tasks.count == 1 && !session.isBusy)
        try Data("retry".utf8).write(to: source)
        context.available = true
        #expect(queue.canRetry(ids[0]))
        await queue.retry(ids[0]); await queue.wait(for: [try #require(queue.tasks.last?.id)])
        #expect(queue.tasks.last?.status == .completed)
        let originSession = FileOperationSession()
        let container = PaneContainerViewModel(access: TransferAccess(), workspace: Workspace(name: "Origin"), session: originSession, transfers: TransferManager(session: originSession))
        let second = container.panes[1].operations
        #expect(second.transferContextAvailable?() == false && !second.canTransfer)
        container.setLayout(.verticalSplit)
        #expect(second.transferContextAvailable?() == true && second.canTransfer)
        container.setLayout(.onePane)
        #expect(second.transferContextAvailable?() == false && !second.canTransfer)
    }

    private func operations(_ count: Int) -> [FileOperation] {
        (0..<count).map { .copy(URL(fileURLWithPath: "/synthetic/source/\($0)"), to: URL(fileURLWithPath: "/synthetic/destination")) }
    }
    private func until(_ predicate: () async -> Bool) async {
        for _ in 0..<200 { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        Issue.record("Timed out waiting for worker")
    }
}

private actor HoldingTransfers: FileOperationsProviding {
    var started = 0
    var maximum = 0
    private var active = 0
    private var released = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func release() { released = true; let values = waiters; waiters = []; values.forEach { $0.resume() } }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        started += 1; active += 1; maximum = max(maximum, active)
        defer { active -= 1 }
        if !released { await withCheckedContinuation { waiters.append($0) } }
        try Task.checkCancellation()
        return .completed(destination: operation.source, replacedItemInTrash: nil)
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}

private struct TransferFixture {
    let root: URL
    var destination: URL { root.appendingPathComponent("Destination") }
    let service = FileOperationsService()
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderTransfer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    }
    func file(_ name: String, megabytes: Int) throws -> URL {
        let url = root.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o640])
        let writer = try FileHandle(forWritingTo: url); defer { try? writer.close() }
        let chunk = Data(repeating: 0xA7, count: 1024 * 1024)
        for _ in 0..<megabytes { try writer.write(contentsOf: chunk) }
        return url
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
private final class TransferAccess: FolderAccessProviding {
    var homeDirectory: URL? { nil }
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
}

@MainActor
private final class TransferTestContext { var available = true }
