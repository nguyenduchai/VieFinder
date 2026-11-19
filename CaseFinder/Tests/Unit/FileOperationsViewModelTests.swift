import AppKit
import Testing
@testable import CaseFinder

@MainActor
struct FileOperationsViewModelTests {
    @Test func copyCutAndPasteOwnOnlyTheirClipboardIntent() throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = FileClipboardService(pasteboard: pasteboard)
        let urls = [fixture.root.appendingPathComponent("a"), fixture.root.appendingPathComponent("b")]
        for url in urls { try Data().write(to: url) }
        service.write(urls, cut: true)
        #expect(service.read().urls == urls)
        #expect(service.read().isCut)
        service.consumed([urls[0]])
        #expect(service.read().urls == [urls[1]])
        #expect(service.read().isCut)
        pasteboard.clearContents()
        pasteboard.writeObjects([urls[0] as NSURL])
        #expect(!service.read().isCut)
        service.consumed([urls[1]])
        #expect(service.read().urls == [urls[0]])
        service.write(urls, cut: false)
        #expect(!service.read().isCut)
    }

    @Test func applyToAllIsLimitedToTheCurrentBatch() async throws {
        let fixture = OperationModelFixture()
        defer { fixture.release() }
        await fixture.browser.navigate(to: fixture.folder)
        let task = Task { await fixture.model.run(fixture.operations) }
        try await waitForConflict(fixture.model)
        #expect(fixture.model.isBusy)
        await fixture.browser.navigate(to: URL(fileURLWithPath: "/synthetic/elsewhere"))
        #expect(fixture.browser.currentURL == fixture.folder)
        fixture.model.decideConflict(ConflictDecision(choice: .skip, applyToAll: true))
        await task.value
        #expect(fixture.model.status == "0 completed, 2 skipped.")
        #expect(!fixture.model.isBusy)
        let again = Task { await fixture.model.run([fixture.operations[0]]) }
        try await waitForConflict(fixture.model)
        fixture.model.decideConflict(ConflictDecision(choice: .cancel, applyToAll: false))
        await again.value
        #expect(fixture.model.status.contains("cancelled remaining"))
        #expect(await fixture.service.resolutions == [.skip, .skip])
    }

    @Test func cancelStopsRemainingItemsAndRetainsCompletedResults() async throws {
        let fixture = OperationModelFixture(firstCompletes: true)
        defer { fixture.release() }
        await fixture.browser.navigate(to: fixture.folder)
        let task = Task { await fixture.model.run(fixture.operations) }
        try await waitForConflict(fixture.model)
        fixture.model.decideConflict(ConflictDecision(choice: .cancel, applyToAll: false))
        await task.value
        #expect(fixture.model.status == "1 completed, 0 skipped; cancelled remaining items.")
        #expect(fixture.browser.failure == nil)
        #expect(!fixture.browser.operationsInProgress)
    }

    @Test func changedDestinationPromptsAgainEvenWithApplyToAll() async throws {
        let fixture = OperationModelFixture(changesOnce: true)
        defer { fixture.release() }
        await fixture.browser.navigate(to: fixture.folder)
        let task = Task { await fixture.model.run([fixture.operations[0]]) }
        try await waitForConflict(fixture.model)
        let initialID = fixture.model.conflict?.id
        fixture.model.decideConflict(ConflictDecision(choice: .replace, applyToAll: true))
        try await waitForConflict(fixture.model)
        #expect(fixture.model.conflict?.id != initialID)
        fixture.model.decideConflict(ConflictDecision(choice: .skip, applyToAll: false))
        await task.value
        #expect(fixture.model.status == "0 completed, 1 skipped.")
    }

    @Test func errorStopsBatchAndRefreshDoesNotHideFailure() async {
        let fixture = OperationModelFixture(fails: true)
        defer { fixture.release() }
        await fixture.browser.navigate(to: fixture.folder)
        await fixture.model.run(fixture.operations)
        #expect(fixture.model.status.contains("stopped after an error"))
        #expect(fixture.browser.failure?.title == "File operation failed")
        #expect(!fixture.model.isBusy)
        #expect(await fixture.service.calls == 1)
    }

    @Test func cutIsNotPerformedUntilPasteAndSuccessfulMoveConsumesIt() async {
        let fixture = OperationModelFixture(firstCompletes: true)
        defer { fixture.release() }
        await fixture.browser.navigate(to: fixture.folder)
        fixture.clipboard.write([fixture.source], cut: true)
        #expect(await fixture.service.calls == 0)
        await fixture.model.paste()
        #expect(await fixture.service.calls == 1)
        #expect(fixture.clipboard.read().urls.isEmpty)
    }

    @Test func partialCutPasteKeepsSkippedItemsPending() async throws {
        let fixture = OperationModelFixture(firstCompletes: true)
        defer { fixture.release() }
        await fixture.browser.navigate(to: fixture.folder)
        let second = fixture.source.appendingPathExtension("2")
        fixture.clipboard.write([fixture.source, second], cut: true)
        let task = Task { await fixture.model.paste() }
        try await waitForConflict(fixture.model)
        fixture.model.decideConflict(ConflictDecision(choice: .skip, applyToAll: false))
        await task.value
        #expect(fixture.clipboard.read().urls == [second])
        #expect(fixture.clipboard.read().isCut)
        #expect(fixture.model.status == "1 completed, 1 skipped.")
    }

    private func waitForConflict(_ model: FileOperationsViewModel) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while model.conflict == nil, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.conflict != nil)
        if model.conflict == nil { throw CocoaError(.userCancelled) }
    }
}

@MainActor
private struct OperationModelFixture {
    let folder = URL(fileURLWithPath: "/synthetic/visible")
    let source = URL(fileURLWithPath: "/synthetic/source")
    let browser: FileBrowserViewModel
    let model: FileOperationsViewModel
    let service: StubOperations
    let clipboard: FileClipboardService
    let pasteboard: NSPasteboard
    var operations: [FileOperation] { [.copy(source, to: folder), .copy(source.appendingPathExtension("2"), to: folder)] }

    init(firstCompletes: Bool = false, changesOnce: Bool = false, fails: Bool = false) {
        service = StubOperations(firstCompletes: firstCompletes, changesOnce: changesOnce, fails: fails)
        let access = OperationTestAccess()
        browser = FileBrowserViewModel(files: OperationTestListing(), access: access, opener: OperationTestOpener())
        pasteboard = .withUniqueName()
        clipboard = FileClipboardService(pasteboard: pasteboard)
        model = FileOperationsViewModel(browser: browser, service: service, access: access, clipboard: clipboard)
    }
    func release() { pasteboard.releaseGlobally() }
}

private actor StubOperations: FileOperationsProviding {
    var calls = 0
    var resolutions: [ConflictChoice] = []
    let firstCompletes: Bool
    var changesOnce: Bool
    let fails: Bool
    init(firstCompletes: Bool, changesOnce: Bool, fails: Bool) {
        self.firstCompletes = firstCompletes; self.changesOnce = changesOnce; self.fails = fails
    }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        calls += 1
        if fails { throw CocoaError(.fileWriteNoPermission) }
        if calls == 1 && firstCompletes { return .completed(destination: operation.source, replacedItemInTrash: nil) }
        if let choice {
            resolutions.append(choice)
            if changesOnce { changesOnce = false }
            else { return .skipped }
        }
        return .conflict(FileConflict(destination: URL(fileURLWithPath: "/synthetic/conflict"), stamp: FileEntryStamp(device: 1, inode: 2, size: 3, modifiedSeconds: 4, modifiedNanoseconds: 0, changedSeconds: 4, changedNanoseconds: 0), canReplace: true))
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}

private actor OperationTestListing: FileSystemProviding {
    func contents(of url: URL) async throws -> [FileItem] { [] }
}
@MainActor private final class OperationTestAccess: FolderAccessProviding {
    var homeDirectory: URL? { nil }
    func hasGrant(for url: URL) -> Bool { false }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
}
@MainActor private final class OperationTestOpener: FileOpening { func open(_ url: URL) throws {} }
