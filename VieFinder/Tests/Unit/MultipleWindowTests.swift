import AppKit
import Testing
@testable import VieFinder

struct WindowArchiveTests {
    @Test func versionTwoRoundTripAndInvalidWindowReferences() throws {
        let a = Workspace(name: "A"), b = Workspace(name: "B")
        let first = SavedWindow(workspaceID: a.id, frame: WindowFrame(CGRect(x: 30, y: 50, width: 1200, height: 700)), sidebarVisible: false)
        let second = SavedWindow(workspaceID: b.id)
        let archive = WorkspaceArchive(version: 2, workspaces: [a, b], activeWorkspaceID: b.id,
                                       windows: [first, second], activeWindowID: second.id)
        try archive.validate()
        #expect(try JSONDecoder().decode(WorkspaceArchive.self, from: JSONEncoder().encode(archive)) == archive)
        var invalid = archive; invalid.windows[1].id = first.id
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = archive; invalid.windows[1].workspaceID = a.id
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = archive; invalid.windows[1].workspaceID = UUID()
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = archive; invalid.activeWindowID = UUID()
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = archive; invalid.windows[0].frame?.width = -.infinity
        #expect(throws: (any Error).self) { try invalid.validate() }
    }

    @Test func missingVersionTwoWindowListIsRejectedRatherThanReset() throws {
        let workspace = Workspace(name: "Preserved")
        let data = try JSONEncoder().encode(WorkspaceArchive(version: 2, workspaces: [workspace], activeWorkspaceID: workspace.id))
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "windows")
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        }
    }

    @Test func frameRestorationKeepsTitleBarOnAvailableDisplays() throws {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 850)
        let secondary = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let saved = WindowFrame(CGRect(x: -1700, y: 180, width: 1200, height: 700))
        #expect(saved.constrained(to: [primary, secondary], minimum: CGSize(width: 800, height: 420)) == saved.rect)
        let moved = try #require(saved.constrained(to: [primary], minimum: CGSize(width: 800, height: 420)))
        #expect(primary.contains(moved))
        let oversized = WindowFrame(CGRect(x: 9000, y: 9000, width: 9000, height: 9000))
        #expect(oversized.constrained(to: [primary], minimum: CGSize(width: 800, height: 420)) == primary)
        #expect(saved.constrained(to: [], minimum: .zero) == nil)
    }
}

@MainActor
struct MultipleWindowTests {
    @Test func editingOneWindowCannotSaveAnotherWindowsPartiallyRestoredPanes() async throws {
        let a = Workspace(name: "A"), store = WindowMemoryStore()
        var b = Workspace(name: "Restoring B")
        b.layout = .verticalSplit; b.activePaneIndex = 1
        for index in 0..<2 { b.panes[index].url = URL(fileURLWithPath: "/synthetic/B\(index)") }
        let windows = [SavedWindow(workspaceID: a.id), SavedWindow(workspaceID: b.id)]
        await store.replace(WorkspaceArchive(version: 2, workspaces: [a, b], activeWorkspaceID: a.id,
                                            windows: windows, activeWindowID: windows[0].id))
        let files = WindowRestorationFiles(heldURL: try #require(b.panes[0].url))
        let fixture = WindowFixture(store: store, files: { files })
        defer { fixture.release() }
        let first = await fixture.first()
        let second = WorkspaceViewModel(library: fixture.library, window: windows[1])
        let restore = Task { await second.start() }
        for await _ in files.started.prefix(1) { }
        #expect(second.isRestoring)
        first.panes.setLayout(.verticalSplit)
        await first.panes.activePane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/A"))
        #expect(await fixture.library.flush())
        #expect(await store.archive?.workspaces.first { $0.id == b.id } == b)
        await files.release(); await restore.value
        #expect(second.panes.panes.map { $0.browser.currentURL } == b.panes.map(\.url))
        #expect(await fixture.library.flush())
        var restored = try #require(await store.archive?.workspaces.first { $0.id == b.id })
        #expect(restored.modifiedAt >= b.modifiedAt)
        restored.modifiedAt = b.modifiedAt
        for index in restored.panes.indices { restored.panes[index].tabs = []; restored.panes[index].activeTabID = nil }
        #expect(restored == b)
    }

    @Test func pendingFileDialogPreventsACompetingBatchButOtherWindowsCanNavigate() async throws {
        let fixture = WindowFixture()
        defer { fixture.release() }
        let first = await fixture.first(), second = try await fixture.another()
        await first.panes.activePane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/A"))
        first.panes.activePane.operations.promptForName(rename: false)
        #expect(first.panes.activePane.operations.namePrompt != nil)
        #expect(!second.panes.activePane.operations.isAvailable)
        #expect(!second.panes.activePane.browser.canChooseFolder)
        await second.panes.activePane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/B"))
        #expect(second.panes.activePane.browser.currentURL?.path == "/synthetic/B")
        first.panes.activePane.operations.namePrompt = nil
        #expect(second.panes.activePane.operations.isAvailable)
        #expect(second.panes.activePane.browser.canChooseFolder)
        #expect(await fixture.library.flush())
    }

    @Test func failedSessionLoadPreservesDataAndRetryRestoresAllWindowRecords() async throws {
        let store = WindowMemoryStore(failLoad: true)
        let next = WindowFixture(store: store)
        defer { next.release() }
        await next.library.start()
        #expect(!next.library.isReady && next.library.loadFailure != nil)
        #expect(next.library.makeWindow() == nil)
        #expect(await store.saves == 0)
        let a = Workspace(name: "Retained A"), b = Workspace(name: "Retained B")
        let windows = [SavedWindow(workspaceID: a.id), SavedWindow(workspaceID: b.id)]
        let saved = WorkspaceArchive(version: 2, workspaces: [a, b], activeWorkspaceID: b.id,
                                     windows: windows, activeWindowID: windows[1].id)
        await store.replace(saved); await store.allowLoading()
        await next.library.start()
        #expect(next.library.isReady && next.library.loadFailure == nil)
        #expect(next.library.windows == windows)
        #expect(next.library.activeWindowID == windows[1].id)
        #expect(await next.library.flush())
    }

    @Test func failedSaveRetryKeepsEditsAndExplicitCloseFromDifferentWindows() async throws {
        let store = WindowMemoryStore(failSave: true)
        let next = WindowFixture(store: store)
        defer { next.release() }
        let first = await next.first(), second = try await next.another()
        first.panes.setLayout(.verticalSplit)
        await second.submitName(WorkspaceNamePrompt(workspaceID: second.activeWorkspaceID, name: "Retained B"))
        next.library.closeWindow(second.id)
        #expect(!(await next.library.flush()))
        #expect(next.library.saveFailure != nil)
        await store.allowSaving()
        #expect(await next.library.flush())
        let saved = try #require(await store.archive)
        #expect(saved.windows.map(\.id) == [first.id])
        #expect(saved.workspaces.first { $0.id == first.activeWorkspaceID }?.layout == .verticalSplit)
        #expect(saved.workspaces.first { $0.id == second.activeWorkspaceID }?.name == "Retained B")
        #expect(next.library.saveFailure == nil)
    }

    @Test func phaseFourArchiveMigratesWithoutChangingWorkspaceOrBookmarkState() async throws {
        let store = WindowMemoryStore()
        var a = Workspace(name: "Phase Four")
        a.layout = .verticalSplit; a.activePaneIndex = 1; a.panes[1].url = URL(fileURLWithPath: "/synthetic/retained")
        a.panes[1].backHistory = [URL(fileURLWithPath: "/synthetic")]
        a.splitSizes.horizontal = 0.64; a.storagePolicy = .iCloudAllowed
        let token = FolderBookmark(originalURL: URL(fileURLWithPath: "/synthetic"), data: Data([1, 2]))
        let legacy = WorkspaceArchive(workspaces: [a], activeWorkspaceID: a.id, bookmarks: [token])
        // Actual v1 encoding, with no Phase 5 keys.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json.removeValue(forKey: "windows"); json.removeValue(forKey: "activeWindowID")
        let decoded = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        await store.replace(decoded)
        let fixture = WindowFixture(store: store)
        defer { fixture.release() }
        let model = await fixture.first()
        #expect(model.activeWorkspaceID == a.id)
        #expect(model.panes.layout == .verticalSplit)
        #expect(model.panes.activePane.browser.currentURL == a.panes[1].url)
        #expect(await fixture.library.flush())
        let migrated = try #require(await store.archive)
        #expect(migrated.version == WorkspaceArchive.currentVersion && migrated.windows.count == 1)
        var retained = try #require(migrated.workspaces.first)
        #expect(retained.panes.allSatisfy { $0.tabs.count == 1 && $0.activeTabID == $0.tabs.first?.id })
        for index in retained.panes.indices { retained.panes[index].tabs = []; retained.panes[index].activeTabID = nil }
        #expect(retained.modifiedAt >= a.modifiedAt)
        retained.modifiedAt = a.modifiedAt
        #expect(retained == a)
        #expect(migrated.bookmarks == [token])
    }

    @Test func twoWindowsKeepPathsHistoriesSelectionsLayoutsAndPoliciesIndependent() async throws {
        let fixture = WindowFixture()
        defer { fixture.release() }
        let first = await fixture.first()
        let second = try await fixture.another()
        first.panes.setLayout(.verticalSplit); first.panes.activate(first.panes.panes[1])
        second.panes.setLayout(.horizontalSplit)
        let a = URL(fileURLWithPath: "/synthetic/A"), b = URL(fileURLWithPath: "/synthetic/B")
        await first.panes.activePane.browser.navigate(to: a)
        await first.panes.activePane.browser.navigate(to: a.appendingPathComponent("Child"))
        await second.panes.activePane.browser.navigate(to: b)
        first.panes.activePane.browser.selection = [a]
        first.panes.splitSizes.horizontal = 0.62
        first.sidebarVisible = false
        #expect(second.sidebarVisible)
        second.panes.splitSizes.horizontal = 0.38
        await second.setStoragePolicy(.unrestricted)
        #expect(first.panes !== second.panes)
        #expect(first.panes.activePane.browser.backHistory == [a])
        #expect(second.panes.activePane.browser.backHistory.isEmpty)
        #expect(second.panes.activePane.browser.selection.isEmpty)
        #expect(first.activeWorkspace.storagePolicy == .localOnly)
        #expect(first.panes.layout == .verticalSplit && second.panes.layout == .horizontalSplit)
        #expect(await fixture.library.flush())
        let archive = try #require(await fixture.store.archive)
        #expect(archive.windows.count == 2)
        #expect(archive.windows.first { $0.id == first.id }?.sidebarVisible == false)
        #expect(archive.windows.first { $0.id == second.id }?.sidebarVisible == true)
        #expect(archive.workspaces.first { $0.id == first.activeWorkspaceID }?.splitSizes.horizontal == 0.62)
        #expect(archive.workspaces.first { $0.id == second.activeWorkspaceID }?.splitSizes.horizontal == 0.38)
    }

    @Test func selectingOrOpeningAnOwnedWorkspaceRaisesItsWindowWithoutOverwritingEither() async throws {
        let fixture = WindowFixture()
        defer { fixture.release() }
        let first = await fixture.first(), second = try await fixture.another()
        let firstPanes = first.panes, secondPanes = second.panes
        var raised: [UUID] = []
        fixture.library.showWindow = { raised.append($0) }
        await second.select(first.activeWorkspaceID)
        #expect(fixture.library.makeWindow(workspaceID: first.activeWorkspaceID) == nil)
        #expect(raised == [first.id, first.id])
        #expect(first.panes === firstPanes && second.panes === secondPanes)
        #expect(first.activeWorkspaceID != second.activeWorkspaceID)
        #expect(fixture.library.windows.count == 2)
        #expect(await fixture.library.flush())
    }

    @Test func sharedCatalogNamingAndDeletionCannotRemoveAnotherWindowsWorkspace() async throws {
        let fixture = WindowFixture()
        defer { fixture.release() }
        let first = await fixture.first(), second = try await fixture.another()
        await first.submitName(WorkspaceNamePrompt(workspaceID: first.activeWorkspaceID, name: "Hồ sơ A"))
        #expect(second.workspaces.contains { $0.name == "Hồ sơ A" })
        #expect(second.nameError(" hồ sơ a ", excluding: nil) != nil)
        let protected = first.activeWorkspaceID
        await second.delete(protected)
        #expect(fixture.library.workspaces.contains { $0.id == protected })
        let removed = second.activeWorkspaceID
        await second.delete(removed)
        #expect(!first.workspaces.contains { $0.id == removed })
        #expect(first.activeWorkspaceID == protected)
        #expect(second.activeWorkspaceID != protected && second.activeWorkspaceID != removed)
        #expect(fixture.library.windows.count == 2)
        #expect(await fixture.library.flush())
    }

    @Test func closingOneWindowRetainsItsWorkspaceAndReopeningRebindsOperationOwnership() async throws {
        let fixture = WindowFixture()
        defer { fixture.release() }
        let first = await fixture.first(), second = try await fixture.another()
        let id = second.activeWorkspaceID, container = second.panes
        let folder = URL(fileURLWithPath: "/synthetic/Closed")
        await container.activePane.browser.navigate(to: folder)
        fixture.library.closeWindow(second.id)
        #expect(second.isClosed)
        #expect(fixture.library.windows.map(\.id) == [first.id])
        #expect(!container.activePane.operations.isAvailable)
        #expect(await fixture.library.flush())
        let record = try #require(fixture.library.makeWindow(workspaceID: id))
        let reopened = WorkspaceViewModel(library: fixture.library, window: record)
        await reopened.start()
        #expect(reopened.panes === container)
        #expect(reopened.panes.activePane.browser.currentURL == folder)
        #expect(reopened.panes.activePane.operations.isAvailable)
        #expect(await fixture.library.flush())
    }

    @Test func relaunchRestoresEveryWindowAndDoesNotResurrectAnExplicitlyClosedWindow() async throws {
        let store = WindowMemoryStore(), fixture = WindowFixture()
        defer { fixture.release() }
        let first = await fixture.first(), second = try await fixture.another(), third = try await fixture.another()
        let firstFrame = CGRect(x: 50, y: 60, width: 1200, height: 700)
        let secondFrame = CGRect(x: 140, y: 100, width: 1000, height: 620)
        fixture.library.updateFrame(firstFrame, for: first.id); fixture.library.updateFrame(secondFrame, for: second.id)
        first.panes.setLayout(.horizontalSplit); second.panes.setLayout(.verticalSplit)
        first.sidebarVisible = false
        await first.panes.panes[1].browser.navigate(to: URL(fileURLWithPath: "/synthetic/Two-B"))
        await second.panes.panes[1].browser.navigate(to: URL(fileURLWithPath: "/synthetic/Two"))
        first.panes.activate(first.panes.panes[1]); second.panes.activate(second.panes.panes[1])
        fixture.library.closeWindow(third.id); fixture.library.focus(first.id)
        #expect(await fixture.library.flush())
        await store.replace(try #require(await fixture.store.archive))
        let next = WindowFixture(store: store)
        defer { next.release() }
        await next.library.start()
        var restored: [WorkspaceViewModel] = []
        for record in next.library.windows {
            let model = WorkspaceViewModel(library: next.library, window: record)
            await model.start(); restored.append(model)
        }
        #expect(restored.count == 2)
        #expect(restored.first { $0.id == first.id }?.sidebarVisible == false)
        #expect(restored.first { $0.id == second.id }?.sidebarVisible == true)
        #expect(next.library.activeWindowID == first.id)
        #expect(next.library.windows.first { $0.id == first.id }?.frame?.rect == firstFrame)
        #expect(next.library.windows.first { $0.id == second.id }?.frame?.rect == secondFrame)
        #expect(restored.first { $0.id == first.id }?.panes.activePane.browser.currentURL?.path == "/synthetic/Two-B")
        #expect(restored.first { $0.id == second.id }?.panes.activePane.browser.currentURL?.path == "/synthetic/Two")
        #expect(next.library.workspaces.contains { $0.id == third.activeWorkspaceID })
        #expect(await next.library.flush())
    }

    @Test func allWindowsParticipateInMutationAndQuitGateIncludingBackgroundOwner() async throws {
        let held = WindowHeldOperations()
        // Use the held actor through the same composition as the real app.
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let library = WorkspaceLibrary(store: WindowMemoryStore(), access: WindowAccess(), files: { WindowFiles() },
            operations: held, opener: WindowOpener(), clipboard: FileClipboardService(pasteboard: board))
        await library.start()
        let first = WorkspaceViewModel(library: library, window: library.windows[0]); await first.start()
        let record = try #require(library.makeWindow())
        let second = WorkspaceViewModel(library: library, window: record); await second.start()
        let folder = URL(fileURLWithPath: "/synthetic/Work")
        let task = Task { await second.panes.activePane.operations.run([.newFolder(folder, name: "Held")]) }
        for await _ in held.started.prefix(1) { }
        #expect(library.hasPendingInteraction)
        #expect(!first.canClose && !second.canClose)
        #expect(!first.panes.activePane.operations.isAvailable)
        #expect(!first.panes.activePane.browser.canChooseFolder)
        library.closeWindow(second.id)
        #expect(library.windows.count == 2)
        #expect(library.makeWindow() == nil)
        await first.panes.activePane.operations.run([.newFolder(folder, name: "Blocked")])
        #expect(await held.calls == 1)
        await held.release(); await task.value
        #expect(!library.hasPendingInteraction)
        #expect(await library.flush())
    }

    @Test func sharedWriterCoalescesConcurrentWindowEditsWithoutLosingEitherState() async throws {
        let store = WindowMemoryStore(holdFirstSave: true)
        let next = WindowFixture(store: store)
        defer { next.release() }
        let first = await next.first()
        for await _ in store.started.prefix(1) { }
        let second = try await next.another()
        for index in 0..<12 {
            first.panes.splitSizes.vertical = 0.3 + Double(index) / 100
            second.panes.splitSizes.horizontal = 0.4 + Double(index) / 100
        }
        next.library.updateFrame(CGRect(x: 90, y: 80, width: 1200, height: 700), for: first.id)
        next.library.focus(second.id)
        await store.release()
        #expect(await next.library.flush())
        let archive = try #require(await store.archive)
        #expect(archive.workspaces.first { $0.id == first.activeWorkspaceID }?.splitSizes.vertical == 0.3 + Double(11) / 100)
        #expect(archive.workspaces.first { $0.id == second.activeWorkspaceID }?.splitSizes.horizontal == 0.4 + Double(11) / 100)
        #expect(archive.windows.count == 2 && archive.activeWindowID == second.id)
        #expect(await store.saves <= 3)
    }

    @Test func cutPasteBetweenWindowsRefreshesBothEndsAndKeepsSourceBytes() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let destination = disk.root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let source = disk.root.appendingPathComponent("source.txt")
        try Data("payload".utf8).write(to: source)
        let fixture = WindowFixture(files: { FileSystemService() }, operations: FileOperationsService())
        defer { fixture.release() }
        let first = await fixture.first(), second = try await fixture.another()
        await first.panes.activePane.browser.navigate(to: disk.root)
        await second.panes.activePane.browser.navigate(to: destination)
        first.panes.activePane.browser.selection = [source]
        first.panes.activePane.operations.copySelection(cut: true)
        await second.panes.activePane.operations.paste()
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(!first.panes.activePane.browser.items.contains { $0.url == source })
        #expect(first.panes.activePane.browser.selection.isEmpty)
        #expect(try String(contentsOf: destination.appendingPathComponent("source.txt"), encoding: .utf8) == "payload")
        #expect(await fixture.library.flush())
    }

    @Test func nativePanelAdapterUsesItsOwnerWindowForBothOpenAndDestination() async {
        let access = WindowAccess()
        let owner = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        owner.isReleasedWhenClosed = false
        let adapter = WindowFolderAccess(access: access) { owner }
        _ = await adapter.chooseFolder(startingAt: nil)
        #expect(access.lastWindow === owner)
        access.lastWindow = nil
        _ = await adapter.chooseDestination(startingAt: nil, move: true)
        #expect(access.lastWindow === owner)
        #expect(access.wasMove)
        owner.close()
    }
}

@MainActor private final class WindowFixture {
    let store: WindowMemoryStore
    let library: WorkspaceLibrary
    let board = NSPasteboard.withUniqueName()
    init(store: WindowMemoryStore = WindowMemoryStore(), files: @escaping @MainActor () -> any FileSystemProviding = { WindowFiles() },
         operations: any FileOperationsProviding = WindowOperations()) {
        self.store = store
        library = WorkspaceLibrary(store: store, access: WindowAccess(), files: files, operations: operations,
                                   opener: WindowOpener(), clipboard: FileClipboardService(pasteboard: board))
    }
    func first() async -> WorkspaceViewModel {
        await library.start()
        let model = WorkspaceViewModel(library: library, window: library.windows[0]); await model.start()
        return model
    }
    func another() async throws -> WorkspaceViewModel {
        let record = try #require(library.makeWindow())
        let model = WorkspaceViewModel(library: library, window: record); await model.start()
        return model
    }
    func release() { board.releaseGlobally() }
}
private actor WindowMemoryStore: WorkspaceStoring {
    var archive: WorkspaceArchive?
    var saves = 0
    private var holdFirstSave: Bool
    private var failLoad: Bool
    private var failSave: Bool
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<Void, Never>?
    init(holdFirstSave: Bool = false, failLoad: Bool = false, failSave: Bool = false) {
        self.holdFirstSave = holdFirstSave
        self.failLoad = failLoad; self.failSave = failSave
        (started, signal) = AsyncStream<Void>.makeStream()
    }
    func load() async throws -> WorkspaceArchive? {
        if failLoad { throw CocoaError(.fileReadCorruptFile) }
        return archive
    }
    func save(_ archive: WorkspaceArchive) async throws {
        try archive.validate(); saves += 1
        if failSave { throw CocoaError(.fileWriteNoPermission) }
        if holdFirstSave {
            holdFirstSave = false
            await withCheckedContinuation { continuation = $0; signal.yield(()) }
        }
        self.archive = archive
    }
    func replace(_ archive: WorkspaceArchive) { self.archive = archive }
    func allowLoading() { failLoad = false }
    func allowSaving() { failSave = false }
    func release() { continuation?.resume(); continuation = nil }
}
private actor WindowFiles: FileSystemProviding { func contents(of url: URL) async throws -> [FileItem] { [] } }
private actor WindowRestorationFiles: FileSystemProviding {
    let heldURL: URL
    private var didHold = false
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<Void, Never>?
    init(heldURL: URL) {
        self.heldURL = heldURL; (started, signal) = AsyncStream<Void>.makeStream()
    }
    func contents(of url: URL) async throws -> [FileItem] {
        if url == heldURL, !didHold {
            didHold = true
            await withCheckedContinuation { continuation = $0; signal.yield(()) }
        }
        return []
    }
    func release() { continuation?.resume(); continuation = nil }
}
private actor WindowOperations: FileOperationsProviding {
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult { .skipped }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}
private actor WindowHeldOperations: FileOperationsProviding {
    var calls = 0
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<Void, Never>?
    init() { (started, signal) = AsyncStream<Void>.makeStream() }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        calls += 1
        await withCheckedContinuation { continuation = $0; signal.yield(()) }
        return .skipped
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
    func release() { continuation?.resume(); continuation = nil }
}
@MainActor private final class WindowAccess: WorkspaceAccessProviding {
    let homeDirectory: URL? = nil
    var bookmarks: [FolderBookmark] = []
    let persistenceIssue: String? = nil
    var didChange: (@MainActor () -> Void)?
    weak var lastWindow: NSWindow?
    var wasMove = false
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
    func chooseFolder(startingAt url: URL?, window: NSWindow?) async -> URL? { lastWindow = window; return nil }
    func chooseDestination(startingAt url: URL?, move: Bool, window: NSWindow?) async -> URL? { lastWindow = window; wasMove = move; return nil }
    func restoreBookmarks(_ bookmarks: [FolderBookmark]) async { self.bookmarks = bookmarks }
    func restoredURL(for url: URL) -> URL { url }
}
@MainActor private final class WindowOpener: FileOpening { func open(_ url: URL) throws {} }
