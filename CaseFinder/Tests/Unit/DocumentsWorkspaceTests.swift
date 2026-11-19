import AppKit
import Darwin
import Testing
@testable import CaseFinder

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
        legacy.layout = .quad; legacy.activePaneIndex = 3; legacy.splitSizes.quadTop = 0.62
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

    @Test func versionFourRoundTripKeepsEveryTabAndEvidenceWhileMalformedReferencesFailClosed() throws {
        var workspace = Workspace.documents(name: "Case A")
        let tabs = [SavedBrowserTab(url: URL(fileURLWithPath: "/synthetic/A"), viewMode: .icons),
                    SavedBrowserTab(url: URL(fileURLWithPath: "/synthetic/B"), backHistory: [URL(fileURLWithPath: "/synthetic")], viewMode: .gallery)]
        workspace.panes[0] = SavedPane(url: tabs[1].url, backHistory: tabs[1].backHistory, tabs: tabs, activeTabID: tabs[1].id)
        let source = EvidenceSource(url: URL(fileURLWithPath: "/synthetic/Evidence"), aliases: [URL(fileURLWithPath: "/synthetic/Evidence")])
        let archive = WorkspaceArchive(version: 4, workspaces: [workspace], activeWorkspaceID: workspace.id, evidenceSources: [source])
        try archive.validate()
        #expect(try JSONDecoder().decode(WorkspaceArchive.self, from: JSONEncoder().encode(archive)) == archive)
        var bad: [WorkspaceArchive] = []
        var value = archive; value.workspaces[0].panes[0].activeTabID = UUID(); bad.append(value)
        value = archive; value.workspaces[0].panes[0].tabs[0].id = tabs[1].id; bad.append(value)
        value = archive; value.workspaces[0].panes[0].tabs[0].url = URL(string: "https://example.com"); bad.append(value)
        value = archive; value.workspaces[0].panes[0].url = tabs[0].url; bad.append(value)
        value = archive; value.workspaces[0].panes[0].tabs = (0..<17).map { _ in SavedBrowserTab() }; bad.append(value)
        value = archive; value.version = 3; bad.append(value)
        value = archive; value.version = 5; bad.append(value)
        for item in bad { #expect(throws: (any Error).self) { try item.validate() } }
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        json.removeValue(forKey: "evidenceSources")
        #expect(throws: (any Error).self) { try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json)) }
    }

    @Test func nullTabsAndUnknownViewModesAreRejectedAndOriginalArchiveIsRetained() async throws {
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
        #expect(throws: (any Error).self) { try JSONDecoder().decode(BrowserViewMode.self, from: Data("\"unknown\"".utf8)) }
    }
}

@MainActor
struct DocumentsPaneTests {
    @Test func tabsKeepIndependentHistoriesSelectionsModesAndShareClipboard() async throws {
        let fixture = DocumentsFixture(); defer { fixture.release() }
        let pane = fixture.container.activePane
        let a = URL(fileURLWithPath: "/synthetic/A"), b = URL(fileURLWithPath: "/synthetic/B")
        await pane.browser.navigate(to: a); await pane.browser.navigate(to: a.appendingPathComponent("Child"))
        pane.browser.selection = [a.appendingPathComponent("selected")]; pane.activeTab.viewMode = .icons
        let first = pane.activeTab
        fixture.container.addTab(); let second = pane.activeTab
        await second.browser.navigate(to: b); second.viewMode = .gallery
        #expect(first !== second && first.browser !== second.browser && first.operations !== second.operations)
        await fixture.container.selectTab(first.id, in: pane)
        #expect(pane.browser.backHistory == [a] && pane.browser.selection.count == 1 && pane.activeTab.viewMode == .icons)
        await fixture.container.selectTab(second.id, in: pane)
        #expect(pane.browser.currentURL == b && pane.browser.backHistory.isEmpty && pane.browser.selection.isEmpty)
        #expect(pane.activeTab.viewMode == .gallery)
        // Inactive tab callbacks cannot start a mutation or open a permission panel.
        #expect(!first.operations.isAvailable && !first.browser.canChooseFolder)
        #expect(second.operations.isAvailable)
    }

    @Test func closingRestoredActiveTabLoadsTheNextTabLazilyWithoutLosingHistory() async {
        let files = DocumentsFiles(), fixture = DocumentsFixture(files: { DocumentsFiles() })
        defer { fixture.release() }
        let container = PaneContainerViewModel(files: { files }, access: DocumentsAccess(), clipboard: fixture.clipboard)
        let a = SavedBrowserTab(url: URL(fileURLWithPath: "/synthetic/A"), viewMode: .columns)
        let b = SavedBrowserTab(url: URL(fileURLWithPath: "/synthetic/B"), backHistory: [URL(fileURLWithPath: "/synthetic")])
        let pane = container.activePane
        await pane.restore(SavedPane(url: b.url, backHistory: b.backHistory, tabs: [a, b], activeTabID: b.id))
        #expect(await files.calls == 1)
        #expect(pane.tabs[0].needsLoad && pane.tabs[0].browser.currentURL == nil)
        await container.closeTab(b.id, in: pane)
        #expect(pane.activeTabID == a.id && pane.browser.currentURL == a.url && !pane.activeTab.needsLoad)
        #expect(pane.activeTab.viewMode == .columns && pane.browser.backHistory.isEmpty)
        #expect(await files.calls == 2)
        await container.closeTab(a.id, in: pane)
        #expect(pane.tabs.count == 1)
    }

    @Test func tabLimitAndGlobalPresentationGateDoNotChangeStoredQuadLayoutOrSplitSizes() async {
        let fixture = DocumentsFixture(); defer { fixture.release() }
        let gate = DocumentsGate()
        let container = PaneContainerViewModel(files: { DocumentsFiles() }, access: DocumentsAccess(), clipboard: fixture.clipboard,
                                               allowsOperations: { gate.permitted })
        container.setLayout(.quad); container.splitSizes.quadTop = 0.61
        container.activate(container.panes[3]); container.toggleZoom()
        #expect(container.zoomedPaneID == container.panes[3].id && container.layout == .quad)
        for _ in 0..<20 { container.addTab() }
        #expect(container.activePane.tabs.count == 16)
        let original = container.activePane.activeTabID, other = container.activePane.tabs[0].id
        gate.permitted = false
        await container.selectTab(other, in: container.activePane)
        await container.closeTab(original, in: container.activePane)
        container.toggleZoom()
        #expect(container.activePane.activeTabID == original && container.activePane.tabs.count == 16 && container.zoomedPaneID != nil)
        gate.permitted = true; container.toggleZoom()
        #expect(container.zoomedPaneID == nil && container.layout == .quad && container.splitSizes.quadTop == 0.61)
    }

    @Test func realClipboardTransferRefreshesInactiveTabWithoutChangingItsDraftOrSelection() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let source = disk.root.appendingPathComponent("report.txt"), destination = disk.root.appendingPathComponent("Destination")
        try Data("original".utf8).write(to: source); try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let fixture = DocumentsFixture(files: { FileSystemService() }); defer { fixture.release() }
        let pane = fixture.container.activePane
        await pane.browser.navigate(to: destination); let retained = pane.activeTab
        retained.browser.pathText = "retained draft"
        fixture.container.addTab(); await pane.browser.navigate(to: disk.root)
        pane.browser.selection = [source]; pane.operations.copySelection(cut: false)
        await fixture.container.selectTab(retained.id, in: pane)
        await pane.operations.paste()
        #expect(try Data(contentsOf: destination.appendingPathComponent("report.txt")) == Data(contentsOf: source))
        #expect(pane.browser.items.contains { $0.url.lastPathComponent == "report.txt" })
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
        window.panes.addTab(); #expect(window.panes.activePane.tabs.count == 1)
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

    @Test func reviewedShelfCannotRetargetADifferentTabOrWorkspace() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let source = disk.root.appendingPathComponent("source"), destination = disk.root.appendingPathComponent("Destination")
        try Data("preserved".utf8).write(to: source); try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let fixture = DocumentsFixture(files: { FileSystemService() }); defer { fixture.release() }
        let model = fixture.window; await model.start(); await model.shelf.collect([source])
        await model.panes.activePane.browser.navigate(to: destination)
        model.reviewShelf(move: false); model.confirmShelf(try #require(model.shelfReview))
        model.panes.addTab(); await model.panes.activePane.browser.navigate(to: destination)
        await model.performPendingShelf()
        #expect(model.library.transfers.tasks.isEmpty && !FileManager.default.fileExists(atPath: destination.appendingPathComponent("source").path))
        #expect(await model.flush())
    }

    @Test func paletteExposesOnlyAvailableCommandsAndRunsAfterDismissal() async throws {
        let fixture = DocumentsFixture(); defer { fixture.release() }
        let model = fixture.window; await model.start(); model.showCommandPalette()
        #expect(model.commandPaletteVisible && !model.canClose)
        #expect(!model.paletteCommands.contains(.collect) && !model.paletteCommands.contains(.back) && !model.paletteCommands.contains(.closeTab))
        #expect(model.paletteCommands.contains(.quad))
        model.chooseCommand(.closeTab); #expect(model.commandPaletteVisible)
        model.chooseCommand(.quad)
        #expect(!model.commandPaletteVisible && model.panes.layout == .verticalSplit)
        model.performPendingCommand(); #expect(model.panes.layout == .quad)
        model.performPendingCommand(); #expect(model.panes.layout == .quad)
        #expect(await model.flush())
    }

    @Test func centralSearchIncludesInactiveTabsAndOCRIsExplicitWithNoAutomaticJobs() async throws {
        let fixture = DocumentsFixture(); defer { fixture.release() }
        let model = fixture.window; await model.start()
        let root = URL(fileURLWithPath: "/synthetic/A")
        await model.panes.activePane.browser.navigate(to: root)
        model.panes.addTab(); await model.panes.activePane.browser.navigate(to: URL(fileURLWithPath: "/synthetic/B"))
        model.openCentralSearch(); let search = try #require(model.fileSearch)
        #expect(model.embeddedSearch && model.searchMode == .filenames && !search.isBusy && search.hits.isEmpty && model.indexedSearch == nil)
        search.scope = .workspace
        #expect(Set(search.roots) == [root, URL(fileURLWithPath: "/synthetic/B")])
        let count = model.panes.activePane.tabs.count
        model.panes.addTab(); #expect(model.panes.activePane.tabs.count == count)
        model.selectSearchMode(.indexedText); let ocr = try #require(model.indexedSearch)
        #expect(ocr.workspaceID == model.activeWorkspaceID && ocr.inputs.isEmpty && ocr.jobs.isEmpty && !ocr.isBusy && ocr.result == nil)
        #expect(!ocr.canQueue)
        model.selectSearchMode(.filenames); #expect(model.fileSearch === search)
        model.closeSearch(); #expect(!model.embeddedSearch && model.fileSearch == nil && model.indexedSearch == nil)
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
