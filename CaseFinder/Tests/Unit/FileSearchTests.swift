import Darwin
import Foundation
import Testing
@testable import CaseFinder

struct FileSearchTests {
    @Test func filenamesIgnoreCaseAndAccentsButRemainLiteralAndNeverSearchContentOrParentNames() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        try f.file("A/Nguyễn-Account.PDF", "not searchable content"); try f.file("A/other.txt", "TOKEN-ONLY-IN-CONTENT")
        try f.file("A/AccountFolder/ordinary.txt", "x"); try f.file("A/literal[1].txt", "x")
        let service = FileSearchService()
        let result = try await service.search(f.request("NGUYEN"), progress: { _ in })
        #expect(result.hits.map(\.name) == ["Nguyễn-Account.PDF"])
        #expect(try await service.search(f.request("TOKEN-ONLY"), progress: { _ in }).hits.isEmpty)
        let account = try await service.search(f.request("Account"), progress: { _ in })
        #expect(Set(account.hits.map(\.name)) == ["Nguyễn-Account.PDF", "AccountFolder"])
        #expect(try await service.search(f.request("[1]"), progress: { _ in }).hits.map(\.name) == ["literal[1].txt"])
    }

    @Test func extensionSizeAndKindFiltersUseOnlyReportedRegularFileBytes() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        try f.file("A/small.PDF", "abc"); try f.file("A/large.pdf", "12345"); try f.file("A/other.txt", "abc"); try f.directory("A/folder.pdf")
        let service = FileSearchService()
        var query = FileSearchQuery(fileExtension: ".pdf", minimumBytes: 3, maximumBytes: 3)
        #expect(try await service.search(f.request(query), progress: { _ in }).hits.map(\.name) == ["small.PDF"])
        query.maximumBytes = 5
        #expect(try await service.search(f.request(query), progress: { _ in }).hits.count == 2)
        query = FileSearchQuery(kind: .folders)
        #expect(try await service.search(f.request(query), progress: { _ in }).hits.map(\.name) == ["folder.pdf"])
        query.fileExtension = "pdf"; #expect(throws: FileSearchFailure.self) { try query.normalized() }
    }

    @Test func inclusiveUTCDateDaysHandleBothBoundariesAndLeapDay() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        let day = Date(timeIntervalSince1970: 1_709_164_800) // 2024-02-29 00:00 UTC.
        try f.file("A/before", "x", date: day.addingTimeInterval(-1))
        try f.file("A/start", "x", date: day)
        try f.file("A/end", "x", date: day.addingTimeInterval(86_399))
        try f.file("A/next", "x", date: day.addingTimeInterval(86_400))
        let query = FileSearchQuery(modifiedFromDay: day.addingTimeInterval(300), modifiedThroughDay: day.addingTimeInterval(50_000))
        let result = try await FileSearchService().search(f.request(query), progress: { _ in })
        #expect(Set(result.hits.map(\.name)) == ["start", "end"])
    }

    @Test func invalidBoundsEmptyQueryDraftTextAndUnsupportedDatesAreRejectedBeforeScanning() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        let invalid = [FileSearchQuery(), FileSearchQuery(filename: "\0"), FileSearchQuery(fileExtension: "tar.gz"),
            FileSearchQuery(minimumBytes: -1), FileSearchQuery(minimumBytes: 4, maximumBytes: 3),
            FileSearchQuery(modifiedFromDay: Date(), modifiedThroughDay: Date(timeIntervalSince1970: 0)),
            FileSearchQuery(modifiedFromDay: Date(timeIntervalSinceReferenceDate: .infinity)),
            FileSearchQuery(modifiedFromDay: Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude))]
        for query in invalid {
            await #expect(throws: FileSearchFailure.self) { try await FileSearchService().search(f.request(query), progress: { _ in }) }
        }
        for text in ["bad", "-1", "1.5", "9223372036854775808", "１２"] {
            var form = FileSearchForm(); form.minimumBytes = text
            #expect(throws: FileSearchFailure.self) { try form.query() }
        }
    }

    @Test func workspaceRootsDeduplicateOverlapsAtComponentBoundariesAndFolderScopeStaysLocal() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        try f.file("A/Sub/match-a", "a"); try f.file("AB/match-b", "b"); try f.file("B/match-c", "c")
        let roots = [f.url("A/Sub"), f.url("A"), f.url("A"), f.url("AB"), f.url("B")]
        let service = FileSearchService()
        let workspace = try await service.search(FileSearchRequest(roots: roots, query: FileSearchQuery(filename: "match")), progress: { _ in })
        #expect(workspace.roots.count == 3 && workspace.hits.count == 3 && Set(workspace.hits.map(\.id)).count == 3)
        let folder = try await service.search(f.request("match"), progress: { _ in })
        #expect(folder.hits.map(\.name) == ["match-a"])
        await #expect(throws: FileSearchFailure.self) { try await service.search(FileSearchRequest(roots: [], query: FileSearchQuery(filename: "a")), progress: { _ in }) }
    }

    @Test func hiddenPackagesLinksAndSpecialNamesAreMetadataOnlyAndLinksNeverDescend() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        try f.file("A/.hidden-match", "x"); try f.file("A/Example.app/Contents/match", "x"); try f.file("B/outside-match", "outside")
        try FileManager.default.createSymbolicLink(at: f.url("A/match-link"), withDestinationURL: f.url("B"))
        #expect(mkfifo(f.url("A/match-pipe").path, 0o600) == 0)
        let hash = SearchHashProbe(), service = FileSearchService(tree: FolderCompareService(hasher: hash))
        let result = try await service.search(f.request("match"), progress: { _ in })
        #expect(Set(result.hits.map(\.name)) == [".hidden-match", "match", "match-link", "match-pipe"])
        #expect(!result.hits.contains { $0.entry.relativePath.contains("outside") } && result.hits.contains { $0.entry.kind == .other })
        #expect(await hash.calls == 0)
        await #expect(throws: FileSearchFailure.self) { try await service.search(FileSearchRequest(roots: [f.url("A/match-link")], query: FileSearchQuery(filename: "match")), progress: { _ in }) }
    }

    @Test func missingLaterRootFailsEntireRequestAndChangedResultCannotBeRevealed() async throws {
        let f = try SearchFixture(); defer { f.remove() }; let file = try f.file("A/match", "abc")
        let service = FileSearchService()
        await #expect(throws: FileSearchFailure.self) {
            try await service.search(FileSearchRequest(roots: [f.url("A"), f.url("Missing")], query: FileSearchQuery(filename: "match")), progress: { _ in })
        }
        let result = try await service.search(f.request("match"), progress: { _ in })
        let hit = try #require(result.hits.first)
        try Data("changed".utf8).write(to: file)
        await #expect(throws: FileSearchFailure.self) { try await service.validate(hit) }
    }

    @Test func replacedParentAndDirectorySymlinkCannotReuseCapturedResult() async throws {
        let f = try SearchFixture(); defer { f.remove() }; try f.file("A/Sub/match", "abc")
        let service = FileSearchService(), result = try await service.search(f.request("match"), progress: { _ in })
        try FileManager.default.moveItem(at: f.url("A/Sub"), to: f.url("Moved"))
        try FileManager.default.createSymbolicLink(at: f.url("A/Sub"), withDestinationURL: f.url("Moved"))
        await #expect(throws: FileSearchFailure.self) { try await service.validate(try #require(result.hits.first)) }
    }

    @Test func cancellationAndReadOnlySearchPreserveOriginalDataAndEntryMetadata() async throws {
        let f = try SearchFixture(); defer { f.remove() }; let file = try f.file("A/match", "original")
        let before = try f.attributes(file), bytes = try Data(contentsOf: file), service = FileSearchService()
        _ = try await service.search(f.request("match"), progress: { _ in })
        let early = Task { withUnsafeCurrentTask { $0?.cancel() }; return try await service.search(f.request("match"), progress: { _ in }) }
        await #expect(throws: CancellationError.self) { try await early.value }
        let midway = Task { try await service.search(f.request("match"), progress: { _ in withUnsafeCurrentTask { $0?.cancel() } }) }
        await #expect(throws: CancellationError.self) { try await midway.value }
        #expect(try Data(contentsOf: file) == bytes && f.attributes(file) == before)
    }

    @Test func tenThousandEntriesAndLargeSparseFileNeedNoContentHashOrAllocationByFileSize() async throws {
        let f = try SearchFixture(); defer { f.remove() }
        for index in 0..<10_000 { try Data().write(to: f.url("A/entry-\(index)")) }
        let large = try f.file("A/large.bin", "")
        let writer = try FileHandle(forWritingTo: large); try writer.truncate(atOffset: 128 * 1024 * 1024 * 1024); try writer.close()
        let hash = SearchHashProbe(), service = FileSearchService(tree: FolderCompareService(hasher: hash))
        let clock = ContinuousClock(), start = clock.now
        let many = try await service.search(f.request("entry-"), progress: { _ in })
        #expect(many.hits.count == 10_000 && many.entriesScanned == 10_001)
        let big = try await service.search(f.request(FileSearchQuery(minimumBytes: 100 * 1024 * 1024 * 1024)), progress: { _ in })
        #expect(big.hits.map(\.name) == ["large.bin"] && big.hits[0].entry.size == 128 * 1024 * 1024 * 1024)
        #expect(await hash.calls == 0)
        print("Phase14: 10,001-entry metadata search, two queries: \(start.duration(to: clock.now))")
    }

    @Test func savedQueriesRoundTripAndOlderArchivesDefaultToEmptyWithoutDroppingPriorState() throws {
        var workspace = Workspace(name: "Synthetic"), query = FileSearchQuery(filename: "Account", minimumBytes: 3)
        query.modifiedFromDay = Date(timeIntervalSince1970: 1_700_000_000)
        workspace.smartFolders = [SavedFileSearch(name: "Accounts", definition: FileSearchDefinition(scope: .workspace, query: query))]
        let archive = WorkspaceArchive(version: 3, workspaces: [workspace], activeWorkspaceID: workspace.id)
        try archive.validate()
        let encoded = try JSONEncoder().encode(archive), decoded = try JSONDecoder().decode(WorkspaceArchive.self, from: encoded)
        #expect(decoded == archive)
        var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var list = try #require(json["workspaces"] as? [[String: Any]]); list[0].removeValue(forKey: "smartFolders"); json["workspaces"] = list
        let old = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
        try old.validate(); #expect(old.workspaces[0].smartFolders.isEmpty && old.workspaces[0].panes == workspace.panes)
    }

    @Test func malformedSavedQueriesDuplicatesAndInvalidScopesFailClosed() throws {
        var workspace = Workspace(name: "Synthetic")
        let value = SavedFileSearch(name: "Accounts", definition: FileSearchDefinition(scope: .workspace, query: FileSearchQuery(filename: "account")))
        workspace.smartFolders = [value, value]
        #expect(throws: WorkspaceStoreError.self) { try WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id).validate() }
        var duplicate = value; duplicate.id = UUID(); duplicate.name = "ACCOUNTS"; workspace.smartFolders = [value, duplicate]
        #expect(throws: WorkspaceStoreError.self) { try WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id).validate() }
        workspace.smartFolders = [SavedFileSearch(name: "Invalid", definition: FileSearchDefinition(scope: .folder, query: FileSearchQuery(filename: "x")))]
        #expect(throws: WorkspaceStoreError.self) { try WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id).validate() }
        workspace.smartFolders = []
        let data = try JSONEncoder().encode(WorkspaceArchive(workspaces: [workspace], activeWorkspaceID: workspace.id))
        for invalid: Any in [NSNull(), "wrong", ["bad"]] {
            var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]); var list = try #require(json["workspaces"] as? [[String: Any]])
            list[0]["smartFolders"] = invalid; json["workspaces"] = list
            #expect(throws: (any Error).self) { try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json)) }
        }
    }
}

@MainActor
struct FileSearchViewModelTests {
    @Test func explicitRunScopeChangeInvalidationAndSaveStoreOnlyTheQuery() async throws {
        let f = try SearchFixture(); defer { f.remove() }; try f.file("A/Account", "a"); try f.file("B/Account", "b")
        var saved: SavedFileSearch?
        let model = FileSearchViewModel(workspaceRoots: [f.url("A"), f.url("B")], currentFolder: f.url("A"), save: { saved = $0 }, reveal: { _ in })
        #expect(model.snapshot == nil && !model.canSearch)
        model.form.filename = "account"; #expect(model.hits.isEmpty); model.search(); await settled(model)
        #expect(model.hits.count == 2 && model.snapshot?.roots.count == 2)
        model.selection = model.hits.first?.id; model.scope = .folder
        #expect(model.snapshot == nil && model.selection == nil); model.search(); await settled(model)
        #expect(model.hits.count == 1)
        model.savedName = "Accounts"; model.save(); await savedState(model)
        let value = try #require(saved); #expect(value.definition.folderURL == f.url("A") && value.definition.query.filename == "account" && model.savedID == value.id)
        let reloaded = FileSearchViewModel(workspaceRoots: [], currentFolder: nil, saved: value, save: { _ in }, reveal: { _ in })
        #expect(reloaded.scope == .folder && reloaded.folderRoot == f.url("A") && reloaded.snapshot == nil && reloaded.hits.isEmpty)
    }

    @Test func ignoredCancellationCannotPublishLateResultsOrReleaseBusyStateEarly() async throws {
        let f = try SearchFixture(); defer { f.remove() }; try f.file("A/match", "x")
        let value = try await FileSearchService().search(f.request("match"), progress: { _ in })
        let provider = HeldFileSearch(value)
        let model = FileSearchViewModel(service: provider, workspaceRoots: [f.url("A")], currentFolder: f.url("A"), save: { _ in }, reveal: { _ in })
        model.form.filename = "match"; model.search()
        for _ in 0..<500 { if await provider.started { break }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(await provider.started); model.cancel(); #expect(model.isBusy && !model.canSearch)
        model.form.filename = "new query"; await provider.release(); await settled(model)
        #expect(model.snapshot == nil && model.hits.isEmpty && model.form.filename == "new query")
    }

    @Test func unmountInvalidatesResultsAndChangedHitsNeverInvokeReveal() async throws {
        let f = try SearchFixture(); defer { f.remove() }; let file = try f.file("A/match", "x")
        var reveals = 0
        let model = FileSearchViewModel(workspaceRoots: [f.url("A")], currentFolder: f.url("A"), save: { _ in try await Task.sleep(for: .milliseconds(20)) }, reveal: { _ in reveals += 1 })
        model.form.filename = "match"; model.search(); await settled(model); model.selection = model.hits.first?.id
        try Data("changed".utf8).write(to: file); model.showInPane(); await settled(model)
        #expect(reveals == 0 && model.failure != nil)
        model.search(); await settled(model); model.savedName = "Unmounted query"; model.save()
        #expect(model.isSaving && model.snapshot != nil)
        model.storageDidUnmount(f.url("A/Child"))
        #expect(model.snapshot == nil && model.failure?.contains("disconnected") == true)
        await savedState(model)
        #expect(model.savedID != nil && model.snapshot == nil && reveals == 0)
    }

    @Test func saveFailureRetainsDraftAndWorkspaceQueriesCanBeSavedBeforeOpeningRoots() async throws {
        let model = FileSearchViewModel(workspaceRoots: [], currentFolder: nil,
            save: { _ in throw FileSearchFailure("Injected persistence failure") }, reveal: { _ in })
        model.form.filename = "Account"; model.savedName = "Accounts"
        #expect(model.canSave && !model.canSearch); model.save(); await savedState(model)
        #expect(model.failure?.contains("Injected") == true && model.savedID == nil && model.form.filename == "Account")
        model.scope = .folder; #expect(!model.canSave && !model.canSearch)
    }

    @Test func retryAfterWriterFailureUpdatesTheRetainedQueryInsteadOfCreatingADuplicate() async throws {
        let store = SearchFailingStore()
        let library = WorkspaceLibrary(store: store), window = library.windows[0]
        let model = WorkspaceViewModel(library: library, window: window)
        await model.start(); #expect(await model.flush())
        await store.failOnce()
        model.openSearch(); let search = try #require(model.fileSearch)
        search.form.filename = "Account"; search.savedName = "Accounts"; search.save(); await savedState(search)
        #expect(search.failure != nil && search.savedID == nil && model.activeWorkspace.smartFolders.count == 1)
        let retainedID = try #require(model.activeWorkspace.smartFolders.first?.id)
        search.save(); await savedState(search)
        #expect(search.failure == nil && search.savedID == retainedID && model.activeWorkspace.smartFolders.count == 1)
        #expect(await store.last?.workspaces.first?.smartFolders.first?.id == retainedID)
    }

    @Test func ownerAdmissionSavedQueriesPersistenceIsolationUpdateDeleteAndRevealUseOriginalPane() async throws {
        let f = try SearchFixture(); defer { f.remove() }; try f.file("A/local", "a"); let target = try f.file("B/Account", "abc")
        let store = WorkspaceStore(url: f.url("state.json")), first = WorkspaceViewModel(store: WorkspaceStore(url: f.url("state.json")))
        await first.start()
        let savedWindow = try #require(first.library.makeWindow()); let second = WorkspaceViewModel(library: first.library, window: savedWindow); await second.start()
        await first.panes.panes[0].browser.navigate(to: f.url("A")); await first.panes.panes[1].browser.navigate(to: f.url("B"))
        await second.panes.activePane.browser.navigate(to: f.url("A"))
        let originalPane = first.panes.activePaneID
        first.openSearch(); let search = try #require(first.fileSearch)
        #expect(first.hasPendingFileDialog && !first.canManage && !first.canClose && first.library.makeWindow() == nil)
        first.openBatchRename(); first.openComparison(); first.openDuplicateFinder()
        #expect(first.batchRename == nil && first.comparison == nil && first.duplicateFinder == nil)
        search.form.filename = "Account"; search.search(); await settled(search)
        #expect(search.hits.count == 1)
        search.savedName = "Accounts"; search.save(); await savedState(search)
        #expect(search.failure == nil && first.activeWorkspace.smartFolders.count == 1 && second.activeWorkspace.smartFolders.isEmpty)
        let id = try #require(search.savedID); search.form.fileExtension = ""; search.form.minimumBytes = "3"; search.save(); await savedState(search)
        #expect(first.activeWorkspace.smartFolders.count == 1 && first.activeWorkspace.smartFolders[0].id == id)
        search.search(); await settled(search); search.selection = search.hits.first?.id; search.showInPane(); await settled(search)
        #expect(first.fileSearch == nil && first.panes.activePaneID == originalPane && first.panes.activePane.browser.currentURL?.path == f.url("B").path)
        #expect(first.panes.activePane.browser.selection.contains(target) && second.panes.activePane.browser.currentURL?.path == f.url("A").path)
        #expect(await first.flush())
        let archive = try #require(try await store.load()); #expect(archive.workspaces.first { $0.id == first.activeWorkspaceID }?.smartFolders.count == 1)
        await #expect(throws: FileSearchFailure.self) { try await first.library.saveSearch(SavedFileSearch(name: "ACCOUNTS", definition: first.activeWorkspace.smartFolders[0].definition), for: first.activeWorkspaceID) }
        await first.library.deleteSearch(id, from: first.activeWorkspaceID)
        #expect(first.activeWorkspace.smartFolders.isEmpty && first.panes.activePane.browser.items.contains { $0.url == target })
    }

    private func settled(_ model: FileSearchViewModel) async {
        for _ in 0..<500 { if !model.isBusy { return }; try? await Task.sleep(for: .milliseconds(10)) }; Issue.record("Search did not settle")
    }
    private func savedState(_ model: FileSearchViewModel) async {
        for _ in 0..<500 { if !model.isSaving { return }; try? await Task.sleep(for: .milliseconds(10)) }; Issue.record("Query save did not settle")
    }
}

private actor HeldFileSearch: FileSearching {
    let value: FileSearchSnapshot
    var started = false
    private var continuation: CheckedContinuation<FileSearchSnapshot, Never>?
    init(_ value: FileSearchSnapshot) { self.value = value }
    func search(_ request: FileSearchRequest, progress: @escaping @Sendable (FileSearchProgress) async -> Void) async throws -> FileSearchSnapshot {
        started = true; return await withCheckedContinuation { continuation = $0 }
    }
    func release() { continuation?.resume(returning: value); continuation = nil }
    func validate(_ hit: FileSearchHit) async throws {}
}
private actor SearchHashProbe: HashProviding {
    var calls = 0
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        calls += 1; throw FileSearchFailure("Filename search must never hash content")
    }
}
private actor SearchFailingStore: WorkspaceStoring {
    var last: WorkspaceArchive?
    private var shouldFail = false
    func load() async throws -> WorkspaceArchive? { last }
    func failOnce() { shouldFail = true }
    func save(_ archive: WorkspaceArchive) async throws {
        if shouldFail { shouldFail = false; throw FileSearchFailure("Injected write failure") }
        last = archive
    }
}
private struct SearchFixture: Sendable {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderSearch-\(UUID().uuidString)")
        for path in ["A", "B", "AB"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true) }
    }
    func url(_ path: String) -> URL { root.appendingPathComponent(path) }
    @discardableResult func file(_ path: String, _ text: String, date: Date = Date(timeIntervalSince1970: 1_700_000_000)) throws -> URL {
        let url = url(path); try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url); try FileManager.default.setAttributes([.modificationDate: date, .posixPermissions: 0o600], ofItemAtPath: url.path); return url
    }
    func directory(_ path: String) throws { try FileManager.default.createDirectory(at: url(path), withIntermediateDirectories: true) }
    func request(_ name: String) -> FileSearchRequest { request(FileSearchQuery(filename: name)) }
    func request(_ query: FileSearchQuery) -> FileSearchRequest { FileSearchRequest(roots: [url("A")], query: query) }
    func attributes(_ url: URL) throws -> String {
        var value = stat(); guard lstat(url.path, &value) == 0 else { throw CocoaError(.fileReadUnknown) }
        return "\(value.st_dev)|\(value.st_ino)|\(value.st_size)|\(value.st_mode)|\(value.st_flags)|\(value.st_mtimespec)|\(value.st_ctimespec)|\(value.st_birthtimespec)"
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
