import AppKit
import Testing
@testable import VieFinder

struct WorkspaceStoreTests {
    @Test func roundTripPreservesAllImplementedWorkspaceState() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let store = WorkspaceStore(url: disk.root.appendingPathComponent("state/workspaces.json"))
        #expect(try await store.load() == nil)
        var a = Workspace(name: "Hồ sơ A")
        a.layout = .horizontalSplit; a.activePaneIndex = 1; a.storagePolicy = .iCloudAllowed
        a.splitSizes = PaneSplitSizes(vertical: 0.6, horizontal: 0.4)
        for index in 0..<2 {
            a.panes[index].url = disk.root.appendingPathComponent("Pane\(index)")
            a.panes[index].backHistory = [disk.root]
        }
        let b = Workspace(name: "B")
        let archive = WorkspaceArchive(workspaces: [a, b], activeWorkspaceID: a.id,
                                       bookmarks: [FolderBookmark(originalURL: disk.root, data: Data([1, 2, 3]))])
        try await store.save(archive)
        let reopened = WorkspaceStore(url: disk.root.appendingPathComponent("state/workspaces.json"))
        #expect(try await reopened.load() == archive)
        let attributes = try FileManager.default.attributesOfItem(atPath: disk.root.appendingPathComponent("state/workspaces.json").path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func corruptOrUnsupportedFilesAreNeverOverwritten() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let url = disk.root.appendingPathComponent("workspaces.json")
        let workspace = Workspace(name: "Preserved")
        let archive = WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id)
        for data in [Data("broken json".utf8), try JSONEncoder().encode(WorkspaceArchive(version: 99, workspaces: [workspace], activeWorkspaceID: workspace.id))] {
            try data.write(to: url)
            let store = WorkspaceStore(url: url)
            await #expect(throws: (any Error).self) { try await store.load() }
            await #expect(throws: (any Error).self) { try await store.save(archive) }
            #expect(try Data(contentsOf: url) == data)
        }
    }

    @Test func rejectsMalformedPaneIdentityPathsAndSplits() throws {
        let valid = Workspace(name: "Valid")
        var malformed: [Workspace] = []
        var item = valid; item.panes.removeLast(); malformed.append(item)
        item = valid; item.panes[1].id = item.panes[0].id; malformed.append(item)
        item = valid; item.panes[0].url = URL(string: "https://example.com"); malformed.append(item)
        item = valid; item.splitSizes.vertical = .infinity; malformed.append(item)
        item = valid; item.activePaneIndex = 3; malformed.append(item)
        item = valid; item.name = " "; malformed.append(item)
        for workspace in malformed {
            #expect(throws: (any Error).self) { try WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id).validate() }
        }
    }

    @Test func failedWriteDoesNotReplaceExistingData() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let url = disk.root.appendingPathComponent("parent/workspaces.json")
        let store = WorkspaceStore(url: url)
        _ = try await store.load()
        try Data("A file, not a directory".utf8).write(to: url.deletingLastPathComponent())
        let workspace = Workspace(name: "A")
        await #expect(throws: (any Error).self) { try await store.save(WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id)) }
        #expect(try String(contentsOf: url.deletingLastPathComponent(), encoding: .utf8) == "A file, not a directory")
    }
}

@MainActor
struct WorkspaceViewModelTests {
    @Test func crossWorkspaceCutPasteKeepsIntentAndRefreshesInactiveSource() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let sourceFolder = disk.root.appendingPathComponent("Source")
        let destination = disk.root.appendingPathComponent("Destination")
        for folder in [sourceFolder, destination] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let source = sourceFolder.appendingPathComponent("source.txt")
        try Data("payload".utf8).write(to: source)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboard = FileClipboardService(pasteboard: board)
        let model = WorkspaceViewModel(store: MemoryWorkspaceStore(), access: WorkspaceAccess(),
            opener: WorkspaceOpener(), clipboard: clipboard)
        await model.start()
        let firstID = model.activeWorkspaceID
        let first = model.panes.activePane
        await first.browser.navigate(to: sourceFolder)
        first.browser.selection = [source]
        first.operations.copySelection(cut: true)
        await model.submitName(WorkspaceNamePrompt(name: "Destination Workspace"))
        await model.panes.activePane.browser.navigate(to: destination)
        #expect(clipboard.read().isCut)
        await model.panes.activePane.operations.paste()
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: destination.appendingPathComponent("source.txt"), encoding: .utf8) == "payload")
        #expect(clipboard.read().urls.isEmpty)
        await model.select(firstID)
        #expect(model.panes.activePane === first)
        #expect(first.browser.items.isEmpty)
        #expect(first.browser.selection.isEmpty)
        #expect(await model.flush())
    }

    @Test func inactiveWorkspaceCannotMutateAndAllContainersShareTheWindowGate() async {
        let store = MemoryWorkspaceStore()
        let operations = WorkspaceHeldOperations()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = WorkspaceViewModel(store: store, access: WorkspaceAccess(), files: { WorkspaceFiles() },
            operations: operations, opener: WorkspaceOpener(), clipboard: FileClipboardService(pasteboard: board))
        await model.start()
        let firstID = model.activeWorkspaceID
        let first = model.panes
        await model.submitName(WorkspaceNamePrompt(name: "Second"))
        let secondID = model.activeWorkspaceID
        let second = model.panes
        await model.select(firstID)
        let folder = URL(fileURLWithPath: "/synthetic/Folder")
        await first.activePane.browser.navigate(to: folder)
        let batch = Task { await first.activePane.operations.run([.newFolder(folder, name: "Held")]) }
        for await _ in operations.started.prefix(1) { }
        #expect(second.isBusy)
        await model.select(secondID)
        #expect(model.activeWorkspaceID == firstID)
        await second.activePane.operations.run([.newFolder(folder, name: "Blocked")])
        #expect(await operations.calls == 1)
        await operations.release()
        await batch.value
        #expect(!second.isBusy)
        await model.select(secondID)
        // An asynchronous action queued before switching must never write from a hidden Workspace.
        await first.activePane.operations.run([.newFolder(folder, name: "Late")])
        #expect(await operations.calls == 1)
        #expect(!first.activePane.browser.canChooseFolder)
        #expect(await model.flush())
    }

    @Test func workspacePolicyProtectsRealOperationPathsAndExplicitPolicyChangeAllowsCopy() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let destination = disk.root.appendingPathComponent("Library/CloudStorage/SyntheticProvider")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let source = disk.root.appendingPathComponent("source.txt")
        try Data("unchanged".utf8).write(to: source)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = WorkspaceViewModel(store: MemoryWorkspaceStore(), access: WorkspaceAccess(homeDirectory: disk.root),
            operations: FileOperationsService(), opener: WorkspaceOpener(), clipboard: FileClipboardService(pasteboard: pasteboard))
        await model.start()
        await model.panes.activePane.browser.navigate(to: disk.root)
        await model.panes.activePane.operations.run([.copy(source, to: destination)])
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("source.txt").path))
        #expect(model.panes.activePane.browser.failure?.reason.contains("Storage policy") == true)
        #expect(try String(contentsOf: source, encoding: .utf8) == "unchanged")
        await model.setStoragePolicy(.unrestricted)
        await model.panes.activePane.operations.run([.copy(source, to: destination)])
        #expect(try String(contentsOf: destination.appendingPathComponent("source.txt"), encoding: .utf8) == "unchanged")
        #expect(await model.flush())
    }

    @Test func createRenameSwitchAndDeletePreserveIndependentStateAndDocuments() async throws {
        let fixture = WorkspaceFixture()
        defer { fixture.release() }
        let model = fixture.model
        await model.start()
        let first = model.activeWorkspaceID
        #expect(model.activeWorkspace.storagePolicy == .localOnly)
        model.panes.setLayout(.horizontalSplit)
        let root = URL(fileURLWithPath: "/synthetic/A")
        await model.panes.panes[1].browser.navigate(to: root)
        model.panes.activate(model.panes.panes[1])
        model.panes.splitSizes.horizontal = 0.6
        let original = model.panes
        await model.submitName(WorkspaceNamePrompt(name: "B"))
        let second = model.activeWorkspaceID
        #expect(first != second)
        #expect(model.panes.layout == model.library.settings.defaultLayout)
        #expect(model.inspectorVisible && model.shelfVisible)
        #expect(model.activeWorkspace.storagePolicy == .localOnly)
        await model.setStoragePolicy(.unrestricted)
        await model.submitName(WorkspaceNamePrompt(workspaceID: second, name: "Renamed"))
        await model.select(first)
        #expect(model.panes === original)
        #expect(model.panes.layout == .horizontalSplit)
        #expect(model.panes.activePane.browser.currentURL == root)
        #expect(model.panes.splitSizes.horizontal == 0.6)
        #expect(model.activeWorkspace.storagePolicy == .localOnly)
        await model.delete(second)
        #expect(model.workspaces.count == 1)
        #expect(await fixture.operations.calls == 0)
        await model.delete(first)
        #expect(model.workspaces.count == 1)
        #expect(model.activeWorkspaceID != first)
        #expect(model.activeWorkspace.storagePolicy == .localOnly)
        #expect(await model.flush())
    }

    @Test func reopenRestoresHiddenPanePathsHistoriesLayoutActivePanePolicyAndSizes() async {
        let store = MemoryWorkspaceStore()
        let fixture = WorkspaceFixture(store: store)
        defer { fixture.release() }
        await fixture.model.start()
        let model = fixture.model
        model.panes.setLayout(.horizontalSplit)
        for pane in model.panes.panes {
            await pane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/\(pane.number)"))
            await pane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/\(pane.number)/Child"))
        }
        model.panes.activate(model.panes.panes[1])
        model.panes.setLayout(.verticalSplit)
        model.panes.splitSizes.vertical = 0.63
        await model.setStoragePolicy(.iCloudAllowed)
        let id = model.activeWorkspaceID
        let ids = model.panes.panes.map(\.id)
        #expect(await model.flush())
        let reopened = WorkspaceFixture(store: store)
        defer { reopened.release() }
        await reopened.model.start()
        #expect(reopened.model.activeWorkspaceID == id)
        #expect(reopened.model.panes.layout == .verticalSplit)
        #expect(reopened.model.panes.panes.map(\.id) == ids)
        #expect(reopened.model.panes.activePane.id == ids[1])
        #expect(reopened.model.panes.splitSizes.vertical == 0.63)
        #expect(reopened.model.activeWorkspace.storagePolicy == .iCloudAllowed)
        for pane in reopened.model.panes.panes {
            #expect(pane.browser.currentURL?.path == "/synthetic/\(pane.number)/Child")
            #expect(pane.browser.backHistory.map(\.path) == ["/synthetic/\(pane.number)"])
        }
        #expect(await reopened.model.flush())
    }

    @Test func missingSavedFolderKeepsItsPathAndCanBeReconnected() async {
        let store = MemoryWorkspaceStore()
        var workspace = Workspace(name: "Missing volume")
        let missing = URL(fileURLWithPath: "/synthetic/offline")
        workspace.panes[0].url = missing
        await store.replace(WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id))
        let fixture = WorkspaceFixture(store: store, files: { WorkspaceFiles(fails: true) })
        defer { fixture.release() }
        await fixture.model.start()
        #expect(fixture.model.panes.activePane.browser.failure != nil)
        #expect(fixture.model.panes.activePane.browser.pathText == missing.path)
        #expect(await fixture.model.flush())
        #expect(await store.archive?.workspaces[0].panes[0].url == missing)
    }

    @Test func duplicateNamesAreRejectedAndSwitchingIsBlockedByPendingFileDialogs() async {
        let fixture = WorkspaceFixture()
        defer { fixture.release() }
        let model = fixture.model
        await model.start()
        let first = model.activeWorkspaceID
        await model.submitName(WorkspaceNamePrompt(name: "B"))
        let second = model.activeWorkspaceID
        #expect(model.nameError(" b ", excluding: nil) != nil)
        #expect(model.nameError("B", excluding: second) == nil)
        await model.panes.activePane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/Folder"))
        model.panes.activePane.operations.promptForName(rename: false)
        await model.select(first)
        await model.delete(second)
        await model.setStoragePolicy(.unrestricted)
        #expect(model.activeWorkspaceID == second)
        #expect(model.workspaces.count == 2)
        #expect(model.activeWorkspace.storagePolicy == .localOnly)
        model.panes.activePane.operations.namePrompt = nil
        #expect(await model.flush())
    }

    @Test func failedLoadKeepsManagementDisabledAndDoesNotSave() async {
        let store = MemoryWorkspaceStore(failLoad: true)
        let fixture = WorkspaceFixture(store: store)
        defer { fixture.release() }
        await fixture.model.start()
        #expect(fixture.model.loadFailure != nil)
        #expect(!fixture.model.canManage)
        #expect(await store.saves == 0)
    }

    @Test func failedSaveRemainsVisibleAndRetryFlushSavesNewestState() async {
        let store = MemoryWorkspaceStore(failSave: true)
        let fixture = WorkspaceFixture(store: store)
        defer { fixture.release() }
        await fixture.model.start()
        #expect(!(await fixture.model.flush()))
        #expect(fixture.model.saveFailure != nil)
        await store.allowSaving()
        fixture.model.panes.setLayout(.horizontalSplit)
        fixture.model.panes.splitSizes.horizontal = 0.7
        #expect(await fixture.model.flush())
        #expect(fixture.model.saveFailure == nil)
        #expect(await store.archive?.workspaces[0].splitSizes.horizontal == 0.7)
    }

    @Test func rapidChangesDuringWriterSuspensionPersistLatestSnapshot() async throws {
        let store = MemoryWorkspaceStore(holdFirstSave: true)
        let fixture = WorkspaceFixture(store: store)
        defer { fixture.release() }
        await fixture.model.start()
        for await _ in store.started.prefix(1) { }
        for index in 0..<15 {
            fixture.model.panes.setLayout(index.isMultiple(of: 2) ? .horizontalSplit : .verticalSplit)
        }
        fixture.model.panes.splitSizes.vertical = 0.61
        await store.release()
        #expect(await fixture.model.flush())
        #expect(await store.archive?.workspaces[0].layout == .horizontalSplit)
        #expect(await store.archive?.workspaces[0].splitSizes.vertical == 0.61)
        #expect(await store.saves <= 3)
    }
}

@MainActor
struct BookmarkServiceTests {
    @Test func scopedBookmarkRestoresGrantAndMapsRenamedRoot() async throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let original = disk.root.appendingPathComponent("Original")
        let renamed = disk.root.appendingPathComponent("Renamed")
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
        let codec = BookmarkService()
        let data = try await codec.create(for: original)
        #expect(!data.isEmpty)
        try FileManager.default.moveItem(at: original, to: renamed)
        let access = FolderAccessService(bookmarkService: codec)
        await access.restoreBookmarks([FolderBookmark(originalURL: original, data: data)])
        #expect(access.persistenceIssue == nil)
        #expect(access.hasGrant(for: renamed))
        #expect(access.restoredURL(for: original.appendingPathComponent("Child")).path == renamed.appendingPathComponent("Child").path)
    }

    @Test func malformedBookmarkRetainsTokenAndPathWithVisibleRecoveryIssue() async {
        let access = FolderAccessService()
        let bookmark = FolderBookmark(originalURL: URL(fileURLWithPath: "/synthetic/Unavailable"), data: Data([1, 2, 3]))
        await access.restoreBookmarks([bookmark])
        #expect(access.bookmarks == [bookmark])
        #expect(access.persistenceIssue != nil)
        #expect(access.restoredURL(for: bookmark.originalURL) == bookmark.originalURL)
        #expect(!access.hasGrant(for: bookmark.originalURL))
    }
}

struct StoragePolicyTests {
    @Test(arguments: StoragePolicy.allCases)
    func enforcesAllWriteRoutesAndRetainsReadAndTrashBehavior(policy: StoragePolicy) async throws {
        let underlying = WorkspaceOperations()
        let service = StoragePolicyService(service: underlying, policy: policy) { _ in .otherCloud }
        let source = URL(fileURLWithPath: "/synthetic/cloud/file.txt")
        let cloud = source.deletingLastPathComponent()
        let writes: [FileOperation] = [.copy(source, to: cloud), .move(source, to: cloud), .rename(source, name: "renamed"), .duplicate(source), .newFolder(cloud, name: "folder")]
        for operation in writes {
            if policy == .unrestricted { _ = try await service.perform(operation, choice: nil, expected: nil) }
            else { await #expect(throws: BrowserFailure.self) { try await service.perform(operation, choice: nil, expected: nil) } }
        }
        if policy != .unrestricted { #expect(await underlying.calls == 0) }
        _ = try await service.perform(.trash(source), choice: nil, expected: nil)
        #expect(await underlying.calls == (policy == .unrestricted ? 6 : 1))
    }

    @Test func policyChangeAndConflictRetryAreRecheckedAndDropPreviewIsBlocked() async throws {
        let underlying = WorkspaceOperations()
        let service = StoragePolicyService(service: underlying, policy: .iCloudAllowed) { _ in .iCloud }
        let source = URL(fileURLWithPath: "/synthetic/source")
        let cloud = URL(fileURLWithPath: "/synthetic/cloud")
        _ = try await service.perform(.copy(source, to: cloud), choice: nil, expected: nil)
        await service.setPolicy(.localOnly)
        await #expect(throws: BrowserFailure.self) { try await service.perform(.copy(source, to: cloud), choice: .replace, expected: nil) }
        await #expect(throws: BrowserFailure.self) { try await service.dropAction(for: [source], to: cloud, forceCopy: false) }
        #expect(await underlying.calls == 1)
        _ = try await service.perform(.copy(source, to: cloud), choice: .skip, expected: nil)
    }

    @Test func localWritesRemainAllowedUnderDefaultPolicy() async throws {
        let underlying = WorkspaceOperations()
        let service = StoragePolicyService(service: underlying, policy: .localOnly) { _ in .local }
        _ = try await service.perform(.newFolder(URL(fileURLWithPath: "/synthetic"), name: "Local"), choice: nil, expected: nil)
        #expect(await underlying.calls == 1)
    }

    @Test func recognizedCloudRootsUseComponentBoundariesAndResolveSymlinkParents() throws {
        let disk = try BrowserFixture()
        defer { disk.remove() }
        let home = disk.root.appendingPathComponent("Account")
        let cloud = home.appendingPathComponent("Library/CloudStorage/Provider")
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        let link = disk.root.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: cloud)
        let classifier = StorageLocationClassifier(homeDirectory: home)
        #expect(classifier.location(of: cloud.appendingPathComponent("new/nested")) == .otherCloud)
        #expect(classifier.location(of: link.appendingPathComponent("new")) == .otherCloud)
        #expect(classifier.location(of: home.appendingPathComponent("Library/CloudStorage-Local")) == .local)
        #expect(classifier.location(of: home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")) == .iCloud)
        #expect(classifier.location(of: disk.root.appendingPathComponent("Elsewhere/CloudStorage")) == .local)
    }
}

private actor MemoryWorkspaceStore: WorkspaceStoring {
    var archive: WorkspaceArchive?
    var saves = 0
    let failLoad: Bool
    var failSave: Bool
    var holdFirstSave: Bool
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<Void, Never>?
    init(failLoad: Bool = false, failSave: Bool = false, holdFirstSave: Bool = false) {
        self.failLoad = failLoad; self.failSave = failSave; self.holdFirstSave = holdFirstSave
        (started, signal) = AsyncStream<Void>.makeStream()
    }
    func load() async throws -> WorkspaceArchive? {
        if failLoad { throw CocoaError(.fileReadCorruptFile) }
        return archive
    }
    func save(_ archive: WorkspaceArchive) async throws {
        saves += 1
        if holdFirstSave {
            holdFirstSave = false
            await withCheckedContinuation { continuation = $0; signal.yield(()) }
        }
        if failSave { throw CocoaError(.fileWriteNoPermission) }
        self.archive = archive
    }
    func replace(_ archive: WorkspaceArchive) { self.archive = archive }
    func allowSaving() { failSave = false }
    func release() { continuation?.resume(); continuation = nil }
}

@MainActor private struct WorkspaceFixture {
    let model: WorkspaceViewModel
    let operations = WorkspaceOperations()
    let pasteboard = NSPasteboard.withUniqueName()
    init(store: any WorkspaceStoring = MemoryWorkspaceStore(), files: @escaping @MainActor () -> any FileSystemProviding = { WorkspaceFiles() }) {
        model = WorkspaceViewModel(store: store, access: WorkspaceAccess(), files: files,
            operations: operations, opener: WorkspaceOpener(), clipboard: FileClipboardService(pasteboard: pasteboard))
    }
    func release() { pasteboard.releaseGlobally() }
}
private actor WorkspaceFiles: FileSystemProviding {
    let fails: Bool
    init(fails: Bool = false) { self.fails = fails }
    func contents(of url: URL) async throws -> [FileItem] {
        if fails { throw CocoaError(.fileReadNoSuchFile) }
        return []
    }
}
private actor WorkspaceOperations: FileOperationsProviding {
    var calls = 0
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult { calls += 1; return .skipped }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}
private actor WorkspaceHeldOperations: FileOperationsProviding {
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
    func release() { continuation?.resume(); continuation = nil }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}
@MainActor private final class WorkspaceAccess: WorkspaceAccessProviding {
    let homeDirectory: URL?
    var bookmarks: [FolderBookmark] = []
    var persistenceIssue: String?
    var didChange: (@MainActor () -> Void)?
    init(homeDirectory: URL? = nil) { self.homeDirectory = homeDirectory }
    func hasGrant(for url: URL) -> Bool { false }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
    func restoreBookmarks(_ bookmarks: [FolderBookmark]) async { self.bookmarks = bookmarks }
    func restoredURL(for url: URL) -> URL { url }
}
@MainActor private final class WorkspaceOpener: FileOpening { func open(_ url: URL) throws {} }
