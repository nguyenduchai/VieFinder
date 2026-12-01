import AppKit
import Testing
@testable import VieFinder

@MainActor
struct PaneContainerViewModelTests {
    @Test func startsWithFourDistinctEmptyPanesAndNoListingIO() async {
        let files = PaneTestFiles()
        let fixture = PaneModelFixture(files: { files })
        defer { fixture.release() }
        let model = fixture.model
        #expect(model.layout == .onePane)
        #expect(model.visiblePanes.count == 1)
        #expect(Set(model.panes.map(\.id)).count == 4)
        #expect(model.panes.allSatisfy { $0.browser.currentURL == nil && $0.browser.items.isEmpty })
        #expect(model.panes[0].browser !== model.panes[1].browser)
        #expect(model.panes[0].operations !== model.panes[1].operations)
        #expect(await files.calls == 0)
    }

    @Test func layoutsRetainHiddenStateAndChooseAVisibleActivePane() async {
        let fixture = PaneModelFixture()
        defer { fixture.release() }
        let model = fixture.model
        let a = URL(fileURLWithPath: "/synthetic/A")
        let b = URL(fileURLWithPath: "/synthetic/B")
        model.setLayout(.verticalSplit)
        let fourth = model.panes[1]
        await fourth.browser.navigate(to: a)
        await fourth.browser.navigate(to: b)
        fourth.browser.selection = [b.appendingPathComponent("selected")]
        fourth.browser.pathText = "draft path"
        model.activate(fourth, focus: true)
        #expect(model.activePane === fourth)
        model.setLayout(.onePane)
        #expect(model.visiblePanes.count == 1)
        #expect(model.activePane === model.panes[0])
        model.activate(fourth)
        #expect(model.activePane === model.panes[0])
        model.setLayout(.horizontalSplit)
        #expect(model.visiblePanes.count == 2)
        #expect(model.panes[1] === fourth)
        #expect(fourth.browser.currentURL == b)
        #expect(fourth.browser.backHistory == [a])
        #expect(fourth.browser.selection == [b.appendingPathComponent("selected")])
        #expect(fourth.browser.pathText == "draft path")
    }

    @Test func quadLayoutShowsFourPanesAndKeepsHiddenPaneState() async {
        let fixture = PaneModelFixture()
        defer { fixture.release() }
        let model = fixture.model
        model.setLayout(.quad)
        #expect(model.visiblePanes.count == 4)
        let fourth = model.panes[3]
        await fourth.browser.navigate(to: URL(fileURLWithPath: "/synthetic/D"))
        model.activate(fourth, focus: true)
        #expect(model.activePane === fourth)
        model.setLayout(.verticalSplit)
        #expect(model.activePane === model.panes[0] && model.visiblePanes.count == 2)
        model.setLayout(.quad)
        #expect(model.panes[3] === fourth && fourth.browser.currentURL?.path == "/synthetic/D")
        model.cyclePane(backwards: true)
        #expect(model.activePane === model.panes[3])
    }

    @Test func cyclingAndActivationOnlyAffectVisiblePanes() {
        let fixture = PaneModelFixture()
        defer { fixture.release() }
        let model = fixture.model
        model.cyclePane()
        #expect(model.activePane === model.panes[0])
        model.setLayout(.verticalSplit)
        model.cyclePane(backwards: true)
        #expect(model.activePane === model.panes[1])
        model.cyclePane()
        #expect(model.activePane === model.panes[0])
        let requests = model.panes[1].focusRequest
        model.activate(model.panes[1], focus: true)
        #expect(model.activePane === model.panes[1])
        #expect(model.panes[1].focusRequest == requests + 1)
    }

    @Test func paneHistoriesSelectionsAndErrorsAreIndependent() async {
        let fixture = PaneModelFixture()
        defer { fixture.release() }
        let model = fixture.model
        model.setLayout(.verticalSplit)
        for pane in model.panes {
            let root = URL(fileURLWithPath: "/synthetic/Pane\(pane.number)")
            await pane.browser.navigate(to: root)
            await pane.browser.navigate(to: root.appendingPathComponent("child"))
            pane.browser.selection = [root.appendingPathComponent("selected")]
        }
        await model.panes[0].browser.goBack()
        model.panes[1].browser.pathText = "relative"
        await model.panes[1].browser.submitPath()
        #expect(model.panes[0].browser.forwardHistory.count == 1)
        #expect(model.panes[0].browser.failure == nil)
        #expect(model.panes[1].browser.failure?.title == "Invalid folder path")
        #expect(model.panes[1].browser.currentURL?.lastPathComponent == "child")
        #expect(model.panes[1].browser.backHistory.count == 1)
        #expect(model.panes[1].browser.forwardHistory.isEmpty)
        #expect(model.panes[1].browser.selection.count == 1)
    }

    @Test func pendingListingInOnePaneDoesNotCancelAnother() async {
        let held = PaneHeldFiles()
        var count = 0
        let fixture = PaneModelFixture(files: {
            count += 1
            return count == 1 ? held : PaneTestFiles()
        })
        defer { fixture.release() }
        let a = fixture.model.panes[0].browser
        let b = fixture.model.panes[1].browser
        let first = Task { await a.navigate(to: URL(fileURLWithPath: "/synthetic/A")) }
        for await _ in held.started.prefix(1) { }
        await b.navigate(to: URL(fileURLWithPath: "/synthetic/B"))
        #expect(a.isLoading)
        #expect(b.currentURL?.lastPathComponent == "B")
        await held.release()
        await first.value
        #expect(a.currentURL?.lastPathComponent == "A")
        #expect(!a.isLoading && !b.isLoading)
    }

    @Test func chosenFolderLoadingReleasesThePanelActivationLock() async {
        let held = PaneHeldFiles()
        let access = PaneTestAccess()
        access.selected = URL(fileURLWithPath: "/synthetic/chosen")
        let fixture = PaneModelFixture(files: { held }, access: access)
        defer { fixture.release() }
        fixture.model.setLayout(.verticalSplit)
        let browser = fixture.model.panes[0].browser
        let choosing = Task { await browser.chooseFolder() }
        for await _ in held.started.prefix(1) { }
        #expect(browser.isLoading)
        #expect(!browser.isChoosingFolder)
        fixture.model.activate(fixture.model.panes[1])
        #expect(fixture.model.activePane === fixture.model.panes[1])
        await held.release()
        await choosing.value
    }

    @Test func cutInOnePanePastesAsMoveInAnotherAndRefreshesBoth() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let destination = disk.root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let source = disk.root.appendingPathComponent("payload.txt")
        try Data("preserved bytes".utf8).write(to: source)
        let fixture = PaneModelFixture(files: { FileSystemService() }, operations: FileOperationsService())
        defer { fixture.release() }
        let a = fixture.model.panes[0]
        let b = fixture.model.panes[1]
        await a.browser.navigate(to: disk.root)
        await b.browser.navigate(to: destination)
        a.browser.selection = [source]
        a.operations.copySelection(cut: true)
        #expect(FileManager.default.fileExists(atPath: source.path))
        await b.operations.paste()
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: destination.appendingPathComponent("payload.txt"), encoding: .utf8) == "preserved bytes")
        #expect(!a.browser.items.contains { $0.url == source })
        #expect(b.browser.items.contains { $0.name == "payload.txt" })
        #expect(a.browser.selection.isEmpty)
        #expect(fixture.clipboard.read().urls.isEmpty)
    }

    @Test func copyRefreshPreservesSiblingSelectionHistoryDraftAndError() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let child = disk.root.appendingPathComponent("Child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        let source = disk.root.appendingPathComponent("source.txt")
        let retained = child.appendingPathComponent("retained.txt")
        try Data("source".utf8).write(to: source)
        try Data("retained".utf8).write(to: retained)
        let fixture = PaneModelFixture(files: { FileSystemService() }, operations: FileOperationsService())
        defer { fixture.release() }
        let a = fixture.model.panes[0]
        let b = fixture.model.panes[1]
        await a.browser.navigate(to: disk.root)
        await b.browser.navigate(to: disk.root)
        await b.browser.navigate(to: child)
        b.browser.selection = [retained]
        b.browser.pathText = "relative draft"
        await b.browser.submitPath()
        let failure = b.browser.failure
        await a.operations.run([.copy(source, to: child)])
        #expect(b.browser.items.contains { $0.name == "source.txt" })
        #expect(b.browser.selection == [retained])
        #expect(b.browser.backHistory == [disk.root])
        #expect(b.browser.failure?.title == failure?.title)
        #expect(b.browser.failure?.reason == failure?.reason)
        #expect(b.browser.failure?.url == failure?.url)
        #expect(b.browser.pathText == "relative draft")
        #expect(try Data(contentsOf: child.appendingPathComponent("source.txt")) == Data(contentsOf: source))
    }

    @Test func hiddenPanesRefreshAndMovedOpenFolderReportsFailure() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let child = disk.root.appendingPathComponent("Child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        let fixture = PaneModelFixture(files: { FileSystemService() }, operations: FileOperationsService())
        defer { fixture.release() }
        let owner = fixture.model.panes[0]
        let hidden = fixture.model.panes[1]
        await owner.browser.navigate(to: disk.root)
        await hidden.browser.navigate(to: child)
        await owner.operations.run([.newFolder(child, name: "Added")])
        #expect(hidden.browser.items.contains { $0.name == "Added" })
        await owner.operations.run([.rename(child, name: "Renamed")])
        #expect(hidden.browser.currentURL?.path == child.path)
        #expect(hidden.browser.failure != nil)
        #expect(!hidden.browser.isLoading)
    }

    @Test func replacingFolderRefreshesPanesInsideTheDestinationTree() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let source = disk.root.appendingPathComponent("Source/Bundle")
        let destination = disk.root.appendingPathComponent("Destination")
        let replaced = destination.appendingPathComponent("Bundle")
        let trash = disk.root.appendingPathComponent("IsolatedTrash")
        for directory in [source, replaced.appendingPathComponent("OldChild"), trash] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Data("old".utf8).write(to: replaced.appendingPathComponent("old.txt"))
        try Data("new".utf8).write(to: source.appendingPathComponent("new.txt"))
        let service = FileOperationsService(trash: { url in
            let retained = trash.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: retained)
            return retained
        })
        let fixture = PaneModelFixture(files: { FileSystemService() }, operations: service)
        defer { fixture.release() }
        let owner = fixture.model.panes[0]
        let inside = fixture.model.panes[1].browser
        await owner.browser.navigate(to: source.deletingLastPathComponent())
        await inside.navigate(to: replaced)
        let batch = Task { await owner.operations.run([.copy(source, to: destination)]) }
        try await waitUntil { owner.operations.conflict != nil }
        owner.operations.decideConflict(ConflictDecision(choice: .replace, applyToAll: false))
        await batch.value
        #expect(inside.items.map(\.name) == ["new.txt"])
        #expect(try String(contentsOf: replaced.appendingPathComponent("new.txt"), encoding: .utf8) == "new")
        #expect(try String(contentsOf: trash.appendingPathComponent("Bundle/old.txt"), encoding: .utf8) == "old")
    }

    @Test func externalRefreshWaitsForPendingNavigationThenReloadsWithoutHistoryChange() async throws {
        let held = PaneHeldFiles()
        let fixture = PaneModelFixture(files: { held })
        defer { fixture.release() }
        let browser = fixture.model.panes[0].browser
        let target = URL(fileURLWithPath: "/synthetic/pending")
        let navigation = Task { await browser.navigate(to: target) }
        for await _ in held.started.prefix(1) { }
        await browser.refreshFromOtherPane()
        #expect(browser.isLoading)
        await held.release()
        await navigation.value
        try await waitUntil { await held.calls >= 2 && !browser.isLoading }
        #expect(browser.currentURL == target)
        #expect(browser.backHistory.isEmpty)
        #expect(browser.failure == nil)
    }

    @Test func windowGatePreventsConcurrentMutationAndLayoutChangeButAllowsOtherNavigation() async throws {
        let service = PaneConflictOperations()
        let fixture = PaneModelFixture(operations: service)
        defer { fixture.release() }
        let model = fixture.model
        model.setLayout(.verticalSplit)
        let owner = model.panes[1]
        let other = model.panes[0]
        let directory = URL(fileURLWithPath: "/synthetic/folder")
        await owner.browser.navigate(to: directory)
        let batch = Task { await owner.operations.run([.newFolder(directory, name: "conflict")]) }
        try await waitUntil { owner.operations.conflict != nil }
        #expect(model.isBusy)
        #expect(model.activePane === owner)
        #expect(!other.browser.canChooseFolder)
        #expect(!other.operations.isAvailable)
        model.setLayout(.onePane)
        #expect(model.layout == .verticalSplit)
        await other.operations.run([.newFolder(directory, name: "blocked")])
        #expect(await service.calls == 1)
        await other.browser.navigate(to: directory)
        #expect(other.browser.currentURL == directory)
        owner.operations.decideConflict(ConflictDecision(choice: .cancel, applyToAll: false))
        await batch.value
        #expect(!model.isBusy)
        #expect(other.browser.canChooseFolder)
        #expect(other.operations.isAvailable)
        model.setLayout(.onePane)
        #expect(model.layout == .onePane)
    }

    @Test func pendingDialogsKeepTheirOriginatingPaneAndLayoutVisible() async {
        let fixture = PaneModelFixture()
        defer { fixture.release() }
        let model = fixture.model
        model.setLayout(.verticalSplit)
        let pane = model.panes[1]
        model.activate(pane)
        await pane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/folder"))
        pane.operations.promptForName(rename: false)
        model.setLayout(.onePane)
        model.activate(model.panes[0])
        #expect(model.layout == .verticalSplit)
        #expect(model.activePane === pane)
        pane.operations.namePrompt = nil
        pane.operations.showTrashConfirmation = true
        model.setLayout(.onePane)
        #expect(model.layout == .verticalSplit)
        pane.operations.showTrashConfirmation = false
        model.setLayout(.onePane)
        #expect(model.layout == .onePane)
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !(await condition()), .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        let satisfied = await condition()
        #expect(satisfied)
        if !satisfied { throw CocoaError(.userCancelled) }
    }
}

@MainActor
private struct PaneModelFixture {
    let model: PaneContainerViewModel
    let pasteboard = NSPasteboard.withUniqueName()
    let clipboard: FileClipboardService

    init(files: @escaping @MainActor () -> any FileSystemProviding = { PaneTestFiles() },
         operations: any FileOperationsProviding = PaneNoOpOperations(),
         access: PaneTestAccess = PaneTestAccess()) {
        clipboard = FileClipboardService(pasteboard: pasteboard)
        model = PaneContainerViewModel(files: files, access: access, opener: PaneTestOpener(),
                                      operations: operations, clipboard: clipboard)
    }
    func release() { pasteboard.releaseGlobally() }
}

private actor PaneTestFiles: FileSystemProviding {
    var calls = 0
    func contents(of url: URL) async throws -> [FileItem] { calls += 1; return [] }
}

private actor PaneHeldFiles: FileSystemProviding {
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<[FileItem], Never>?
    var calls = 0
    init() { (started, signal) = AsyncStream<Void>.makeStream() }
    func contents(of url: URL) async throws -> [FileItem] {
        calls += 1
        guard calls == 1 else { return [] }
        return await withCheckedContinuation { continuation = $0; signal.yield(()) }
    }
    func release() { continuation?.resume(returning: []); continuation = nil }
}

private actor PaneNoOpOperations: FileOperationsProviding {
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult { .skipped }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}

private actor PaneConflictOperations: FileOperationsProviding {
    var calls = 0
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        calls += 1
        return .conflict(FileConflict(destination: URL(fileURLWithPath: "/synthetic/conflict"),
            stamp: FileEntryStamp(device: 1, inode: 2, size: 0, modifiedSeconds: 0, modifiedNanoseconds: 0, changedSeconds: 0, changedNanoseconds: 0), canReplace: true))
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .move }
}

@MainActor private final class PaneTestAccess: FolderAccessProviding {
    var selected: URL?
    var homeDirectory: URL? { nil }
    func hasGrant(for url: URL) -> Bool { false }
    func chooseFolder(startingAt url: URL?) async -> URL? { selected }
}
@MainActor private final class PaneTestOpener: FileOpening { func open(_ url: URL) throws {} }
