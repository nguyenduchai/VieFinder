import AppKit
import Darwin
import Testing
@testable import VieFinder

struct DocumentsArchiveTests {
    @Test func migrationRetainsExactLegacyBytesInOnePrivateBackupBeforeWritingVersionFour() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let workspace = Workspace(name: "Preserved")
        let old = WorkspaceArchive(version: 3, workspaces: [workspace], activeWorkspaceID: workspace.id,
            bookmarks: [FolderBookmark(originalURL: disk.root, data: Data([1, 2, 3]))])
        let bytes = try JSONEncoder().encode(old), url = disk.root.appendingPathComponent("workspaces.json")
        try bytes.write(to: url)
        let store = WorkspaceStore(url: url)
        #expect(try await store.load() == old)
        var migrated = old; migrated.version = 4
        try await store.save(migrated); try await store.save(migrated)
        let backups = try FileManager.default.contentsOfDirectory(at: disk.root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("workspaces.pre-v4-") }
        let backup = try #require(backups.first)
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: backup) == bytes)
        #expect((try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        #expect(try await WorkspaceStore(url: url).load() == migrated)
    }
    @Test func newDefaultsDoNotReplaceDecodedLegacyPresentation() throws {
        let fresh = Workspace.documents(name: "Documents")
        #expect(fresh.layout == .verticalSplit && fresh.inspectorVisible && fresh.shelfVisible)
        var legacy = Workspace(name: "Retained")
        legacy.layout = .horizontalSplit; legacy.activePaneIndex = 1; legacy.splitSizes.horizontal = 0.62
        let archive = WorkspaceArchive(version: 3, workspaces: [legacy], activeWorkspaceID: legacy.id)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        var workspaces = try #require(json["workspaces"] as? [[String: Any]])
        workspaces[0].removeValue(forKey: "shelfVisible")
        var panes = try #require(workspaces[0]["panes"] as? [[String: Any]])
        for index in panes.indices { panes[index].removeValue(forKey: "tabs"); panes[index].removeValue(forKey: "activeTabID") }
        workspaces[0]["panes"] = panes; json["workspaces"] = workspaces
        let decoded = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        try decoded.validate()
        #expect(decoded.workspaces == [legacy])
    }

    @Test func currentRoundTripKeepsThePaneViewAndEvidenceWhileMalformedReferencesFailClosed() throws {
        var workspace = Workspace.documents(name: "Case A")
        let tab = SavedBrowserTab(url: URL(fileURLWithPath: "/synthetic/B"), backHistory: [URL(fileURLWithPath: "/synthetic")], viewMode: .icons)
        workspace.panes[0] = SavedPane(url: tab.url, backHistory: tab.backHistory, tabs: [tab], activeTabID: tab.id)
        let source = EvidenceSource(url: URL(fileURLWithPath: "/synthetic/Evidence"), aliases: [URL(fileURLWithPath: "/synthetic/Evidence")])
        let archive = WorkspaceArchive(version: WorkspaceArchive.currentVersion, workspaces: [workspace], activeWorkspaceID: workspace.id, evidenceSources: [source])
        try archive.validate()
        #expect(try JSONDecoder().decode(WorkspaceArchive.self, from: JSONEncoder().encode(archive)) == archive)
        var bad: [WorkspaceArchive] = []
        var value = archive; value.workspaces[0].panes[0].activeTabID = UUID(); bad.append(value)
        value = archive; value.workspaces[0].panes[0].tabs[0].url = URL(string: "https://example.com"); bad.append(value)
        value = archive; value.workspaces[0].panes[0].url = URL(fileURLWithPath: "/synthetic/Other"); bad.append(value)
        value = archive; value.workspaces[0].panes[0].tabs.append(SavedBrowserTab()); bad.append(value)
        value = archive; value.workspaces[0].panes.append(SavedPane()); bad.append(value)
        value = archive; value.version = 3; bad.append(value)
        value = archive; value.version = WorkspaceArchive.currentVersion + 1; bad.append(value)
        for item in bad { #expect(throws: (any Error).self) { try item.validate() } }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        json.removeValue(forKey: "evidenceSources")
        #expect(throws: (any Error).self) { try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json)) }
    }

    @Test func earlierFourPaneTabbedGalleryWorkspacesKeepFourPanesAndTheVisibleTab() throws {
        // A version 4 file as written before four panes, pane tabs, Gallery and saved searches were removed.
        let shown = UUID(), other = UUID(), id = UUID()
        func tab(_ id: UUID, _ path: String, _ mode: String) -> [String: Any] {
            ["id": id.uuidString, "url": URL(fileURLWithPath: path).absoluteString, "backHistory": [], "forwardHistory": [], "viewMode": mode, "showHiddenFiles": true]
        }
        func pane(_ path: String?, tabs: [[String: Any]] = [], active: UUID? = nil) -> [String: Any] {
            var value: [String: Any] = ["id": UUID().uuidString, "backHistory": [], "forwardHistory": [], "tabs": tabs]
            if let path { value["url"] = URL(fileURLWithPath: path).absoluteString }
            if let active { value["activeTabID"] = active.uuidString }
            return value
        }
        let now = Date().timeIntervalSinceReferenceDate
        let workspace: [String: Any] = [
            "id": id.uuidString, "name": "Legacy", "createdAt": now, "modifiedAt": now, "storagePolicy": "localOnly",
            "layout": "quad", "activePaneIndex": 3,
            "splitSizes": ["vertical": 0.4, "horizontal": 0.5, "quadRows": 0.5, "quadTop": 0.5, "quadBottom": 0.5],
            "panes": [pane("/synthetic/B", tabs: [tab(other, "/synthetic/A", "list"), tab(shown, "/synthetic/B", "gallery")], active: shown),
                      pane(nil), pane(nil), pane("/synthetic/Four")],
            "smartFolders": [["id": UUID().uuidString, "name": "PDF", "definition": ["scope": "Workspace", "query": [:]]]]
        ]
        let json: [String: Any] = ["version": 4, "workspaces": [workspace], "activeWorkspaceID": id.uuidString, "windows": [], "evidenceSources": []]
        let decoded = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        try decoded.validate()
        let migrated = try #require(decoded.workspaces.first)
        #expect(migrated.layout == .quad && migrated.activePaneIndex == 3 && migrated.panes.count == 4)
        #expect(migrated.panes[3].url == URL(fileURLWithPath: "/synthetic/Four"))
        #expect(migrated.splitSizes.vertical == 0.4)
        #expect(migrated.panes[0].tabs.map(\.id) == [shown] && migrated.panes[0].activeTabID == shown)
        #expect(migrated.panes[0].url == URL(fileURLWithPath: "/synthetic/B") && migrated.panes[0].tabs[0].viewMode == .list)
        #expect(migrated.panes[0].tabs[0].showHiddenFiles == true)
    }
    @Test func twoPaneFormatFiveWorkspacesGainTwoEmptyPanesAndCentredQuadDividers() throws {
        // A format 5 file, written while the four-pane layout was removed.
        let id = UUID(), tab = UUID(), now = Date().timeIntervalSinceReferenceDate
        let pane: [String: Any] = ["id": UUID().uuidString, "url": URL(fileURLWithPath: "/synthetic/A").absoluteString, "backHistory": [], "forwardHistory": [],
                                   "tabs": [["id": tab.uuidString, "url": URL(fileURLWithPath: "/synthetic/A").absoluteString, "backHistory": [], "forwardHistory": [], "viewMode": "icons"]],
                                   "activeTabID": tab.uuidString]
        let workspace: [String: Any] = ["id": id.uuidString, "name": "Two panes", "createdAt": now, "modifiedAt": now, "storagePolicy": "localOnly",
            "layout": "horizontalSplit", "activePaneIndex": 1, "splitSizes": ["vertical": 0.5, "horizontal": 0.3],
            "panes": [pane, ["id": UUID().uuidString, "backHistory": [], "forwardHistory": [], "tabs": []]]]
        let json: [String: Any] = ["version": 5, "workspaces": [workspace], "activeWorkspaceID": id.uuidString, "windows": [], "evidenceSources": []]
        let decoded = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        try decoded.validate()
        let migrated = try #require(decoded.workspaces.first)
        #expect(migrated.panes.count == 4 && Set(migrated.panes.map(\.id)).count == 4)
        #expect(migrated.layout == .horizontalSplit && migrated.activePaneIndex == 1 && migrated.splitSizes.horizontal == 0.3)
        #expect(migrated.splitSizes.quadRows == 0.5 && migrated.splitSizes.quadTop == 0.5 && migrated.splitSizes.quadBottom == 0.5)
        #expect(migrated.panes[0].tabs.first?.viewMode == .icons && migrated.panes[2].url == nil && migrated.panes[3].url == nil)
    }

    @Test func nullTabsAreRejectedRemovedViewsOpenAsDefaultsAndOriginalArchiveIsRetained() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let workspace = Workspace.documents(name: "Retained")
        let archive = WorkspaceArchive(version: 4, workspaces: [workspace], activeWorkspaceID: workspace.id)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        var workspaces = try #require(json["workspaces"] as? [[String: Any]])
        var panes = try #require(workspaces[0]["panes"] as? [[String: Any]])
        panes[0]["tabs"] = NSNull(); workspaces[0]["panes"] = panes; json["workspaces"] = workspaces
        let data = try JSONSerialization.data(withJSONObject: json), url = disk.root.appendingPathComponent("state.json")
        try data.write(to: url)
        let store = WorkspaceStore(url: url)
        await #expect(throws: (any Error).self) { try await store.load() }
        await #expect(throws: (any Error).self) { try await store.save(archive) }
        #expect(try Data(contentsOf: url) == data)
        #expect(try JSONDecoder().decode(BrowserViewMode.self, from: Data("\"gallery\"".utf8)) == .list)
        #expect(try JSONDecoder().decode(PaneLayout.self, from: Data("\"quad\"".utf8)) == .quad)
        #expect(try JSONDecoder().decode(PaneLayout.self, from: Data("\"future\"".utf8)) == .verticalSplit)
    }
}

@MainActor
struct DocumentsPaneTests {
    @Test func realClipboardTransferBetweenPanesKeepsTheDestinationDraft() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let source = disk.root.appendingPathComponent("report.txt"), destination = disk.root.appendingPathComponent("Destination")
        try Data("original".utf8).write(to: source); try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let fixture = DocumentsFixture(files: { FileSystemService() }); defer { fixture.release() }
        fixture.container.setLayout(.verticalSplit)
        let target = fixture.container.panes[0], origin = fixture.container.panes[1]
        await target.browser.navigate(to: destination)
        target.browser.pathText = "retained draft"
        await origin.browser.navigate(to: disk.root)
        origin.browser.selection = [source]; origin.operations.copySelection(cut: false)
        await target.operations.paste()
        #expect(try Data(contentsOf: destination.appendingPathComponent("report.txt")) == Data(contentsOf: source))
        #expect(target.browser.items.contains { $0.url.lastPathComponent == "report.txt" })
        #expect(fixture.clipboard.read().urls == [source] && !fixture.clipboard.read().isCut)
    }
}

struct FileShelfServiceTests {
    @Test func inlinePreviewRequiresConfirmedRegularLocalEntryAndBoundedSize() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let file = disk.root.appendingPathComponent("file.txt"), link = disk.root.appendingPathComponent("link.txt"), pipe = disk.root.appendingPathComponent("pipe.txt")
        try Data("original".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(mkfifo(pipe.path, 0o600) == 0)
        let service = FileSystemService()
        var item = try await service.item(at: file)
        #expect(item.isRegularFile && item.canPreviewInline)
        #expect(!(try await service.item(at: link)).canPreviewInline)
        #expect(!(try await service.item(at: pipe)).canPreviewInline)
        #expect(!(try await service.item(at: disk.root)).canPreviewInline)
        item.cloudState = .unknown; #expect(!item.canPreviewInline)
        item.cloudState = .cloudOnly; #expect(!item.canPreviewInline)
        item.cloudState = .availableLocally; #expect(item.canPreviewInline)
        let large = disk.root.appendingPathComponent("large.bin")
        try Data().write(to: large); let writer = try FileHandle(forWritingTo: large)
        try writer.truncate(atOffset: 64 * 1024 * 1024 + 1); try writer.close()
        #expect(!(try await service.item(at: large)).canPreviewInline)
        #expect(try Data(contentsOf: file) == Data("original".utf8))
    }
    @Test func collectionDeduplicatesMetadataReferencesWithoutChangingSourceBytesOrTimes() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("source.txt"), bytes = Data("original bytes".utf8)
        try bytes.write(to: url)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)
        let service = FileShelfService(), entries = try await service.capture([url, url])
        #expect(entries.count == 1 && entries[0].url == url)
        try await service.validate(try #require(entries.first))
        let after = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(try Data(contentsOf: url) == bytes)
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        #expect(before[.systemFileNumber] as? NSNumber == after[.systemFileNumber] as? NSNumber)
    }

    @Test func changedMissingRootAndSpecialEntriesAreRejectedBeforeTransfer() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let file = disk.root.appendingPathComponent("original.txt"), pipe = disk.root.appendingPathComponent("pipe")
        try Data("original".utf8).write(to: file)
        let service = FileShelfService(), original = try #require(try await service.capture([file]).first)
        try Data("changed and longer".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await service.validate(original) }
        try FileManager.default.removeItem(at: file)
        await #expect(throws: (any Error).self) { try await service.validate(original) }
        #expect(mkfifo(pipe.path, 0o600) == 0)
        for url in [URL(fileURLWithPath: "/"), pipe] {
            await #expect(throws: (any Error).self) { try await service.capture([url]) }
        }
    }

    @Test func retryAndConflictResolutionRevalidateTheCollectedSourceBeforeCallingEngine() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let source = disk.root.appendingPathComponent("source"), destination = disk.root.appendingPathComponent("Destination")
        try Data("original".utf8).write(to: source); try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("retained".utf8).write(to: destination.appendingPathComponent("source"))
        let entries = try await FileShelfService().capture([source])
        let service = ShelfFileOperationsService(base: FileOperationsService(), entries: entries)
        let operation = FileOperation.copy(source, to: destination)
        guard case let .conflict(conflict) = try await service.perform(operation, choice: nil, expected: nil) else { Issue.record("Expected name conflict"); return }
        try Data("changed after review".utf8).write(to: source)
        await #expect(throws: (any Error).self) { try await service.perform(operation, choice: .keepBoth, expected: conflict.stamp) }
        #expect(try String(contentsOf: destination.appendingPathComponent("source"), encoding: .utf8) == "retained")
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["source"])
        await #expect(throws: (any Error).self) { try await service.perform(.copy(destination, to: disk.root), choice: nil, expected: nil) }
    }
}

@MainActor
struct DocumentsWorkspaceTests {
    @Test func shelfRemovalOnlyDropsReferencesAndCollectionFailureIsAtomic() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let a = disk.root.appendingPathComponent("a"), b = disk.root.appendingPathComponent("b")
        try Data("a".utf8).write(to: a); try Data("b".utf8).write(to: b)
        let shelf = FileShelfViewModel()
        await shelf.collect([a, a]); #expect(shelf.entries.count == 1)
        await shelf.collect([b, disk.root.appendingPathComponent("missing")])
        #expect(shelf.failure != nil && shelf.entries.map(\.url) == [a])
        await shelf.collect([b]); shelf.selection = [Data(a.path.utf8)]; shelf.removeSelection()
        #expect(shelf.entries.map(\.url) == [b] && shelf.selection.isEmpty)
        shelf.clear(); #expect(shelf.entries.isEmpty)
        #expect(try Data(contentsOf: a) == Data("a".utf8) && Data(contentsOf: b) == Data("b".utf8))
    }

    @Test func shelfReviewedCopyUsesQueueRetainsOriginalAndBlocksProtectedMove() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let source = disk.root.appendingPathComponent("source.txt"), destination = disk.root.appendingPathComponent("Destination")
        try Data("preserved".utf8).write(to: source); try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let fixture = DocumentsFixture(files: { FileSystemService() }); defer { fixture.release() }
        let window = fixture.window; await window.start()
        await window.panes.activePane.browser.navigate(to: disk.root)
        window.panes.activePane.browser.selection = [source]; await window.collectOnShelf()
        #expect(window.shelf.entries.count == 1)
        await window.panes.activePane.browser.navigate(to: destination)
        window.reviewShelf(move: false); let review = try #require(window.shelfReview)
        window.confirmShelf(review)
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("source.txt").path))
        await window.performPendingShelf()
        #expect(try Data(contentsOf: destination.appendingPathComponent("source.txt")) == Data(contentsOf: source))
        #expect(window.library.transfers.tasks.count == 1 && window.shelf.entries.count == 1)
        window.library.evidence.replace([EvidenceSource(url: disk.root, aliases: [disk.root])])
        #expect(!window.canMoveShelf)
        window.reviewShelf(move: true); #expect(window.shelfReview == nil)
        #expect(await window.flush())
    }

    @Test func reviewedShelfDoesNothingOnceItsPaneIsHidden() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let source = disk.root.appendingPathComponent("source"), destination = disk.root.appendingPathComponent("Destination")
        try Data("preserved".utf8).write(to: source); try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let fixture = DocumentsFixture(files: { FileSystemService() }); defer { fixture.release() }
        let model = fixture.window; await model.start(); await model.shelf.collect([source])
        model.panes.setLayout(.verticalSplit); model.panes.activate(model.panes.panes[1])
        await model.panes.activePane.browser.navigate(to: destination)
        model.reviewShelf(move: false); model.confirmShelf(try #require(model.shelfReview))
        model.panes.setLayout(.onePane)
        await model.panes.activePane.browser.navigate(to: destination)
        await model.performPendingShelf()
        #expect(model.library.transfers.tasks.isEmpty && !FileManager.default.fileExists(atPath: destination.appendingPathComponent("source").path))
        #expect(await model.flush())
    }

    @Test func paletteExposesOnlyAvailableCommandsAndRunsAfterDismissal() async throws {
        let fixture = DocumentsFixture(); defer { fixture.release() }
        let model = fixture.window; await model.start(); model.showCommandPalette()
        #expect(model.commandPaletteVisible && !model.canClose)
        #expect(!model.paletteCommands.contains(.collect) && !model.paletteCommands.contains(.back))
        #expect(model.paletteCommands.contains(.quad) && model.paletteCommands.contains(.search))
        // The starting layout comes from this Mac's New Workspace default; nothing changes before dismissal.
        let initial = model.panes.layout
        model.chooseCommand(.quad)
        #expect(!model.commandPaletteVisible && model.panes.layout == initial)
        model.performPendingCommand(); #expect(model.panes.layout == .quad && model.panes.visiblePanes.count == 4)
        model.performPendingCommand(); #expect(model.panes.layout == .quad)
        #expect(await model.flush())
    }
    @Test func searchOpensInTheWindowAndUsesEveryPaneFolder() async throws {
        let fixture = DocumentsFixture(); defer { fixture.release() }
        let model = fixture.window; await model.start()
        let root = URL(fileURLWithPath: "/synthetic/A")
        model.panes.setLayout(.verticalSplit)
        await model.panes.panes[0].browser.navigate(to: root)
        await model.panes.panes[1].browser.navigate(to: URL(fileURLWithPath: "/synthetic/B"))
        model.openSearch(); let search = try #require(model.fileSearch)
        #expect(model.embeddedSearch && !search.isBusy && search.hits.isEmpty)
        search.scope = .workspace
        #expect(Set(search.roots) == [root, URL(fileURLWithPath: "/synthetic/B")])
        model.closeSearch(); #expect(!model.embeddedSearch && model.fileSearch == nil)
        #expect(await model.flush())
    }
}

@MainActor
private struct DocumentsFixture {
    let container: PaneContainerViewModel
    let window: WorkspaceViewModel
    let board = NSPasteboard.withUniqueName()
    let clipboard: FileClipboardService
    init(files: @escaping @MainActor () -> any FileSystemProviding = { DocumentsFiles() }) {
        clipboard = FileClipboardService(pasteboard: board)
        container = PaneContainerViewModel(files: files, access: DocumentsAccess(), operations: FileOperationsService(), clipboard: clipboard)
        window = WorkspaceViewModel(store: DocumentsStore(), access: DocumentsAccess(), files: files, clipboard: clipboard)
    }
    func release() { board.releaseGlobally() }
}
private actor DocumentsFiles: FileSystemProviding {
    var calls = 0
    func contents(of url: URL) async throws -> [FileItem] { calls += 1; return [] }
}
private actor DocumentsStore: WorkspaceStoring {
    var archive: WorkspaceArchive?
    func load() async throws -> WorkspaceArchive? { archive }
    func save(_ archive: WorkspaceArchive) async throws { self.archive = archive }
}
@MainActor private final class DocumentsAccess: WorkspaceAccessProviding {
    var homeDirectory: URL? { nil }
    var bookmarks: [FolderBookmark] = []
    var persistenceIssue: String?
    var didChange: (@MainActor () -> Void)?
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
    func restoreBookmarks(_ bookmarks: [FolderBookmark]) async { self.bookmarks = bookmarks }
    func restoredURL(for url: URL) -> URL { url }
}

@MainActor private final class DocumentsGate { var permitted = true }
