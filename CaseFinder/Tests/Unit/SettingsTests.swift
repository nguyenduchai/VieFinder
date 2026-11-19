import Foundation
import Testing
@testable import CaseFinder

@MainActor
struct SettingsTests {
    @Test func firstLaunchUsesInfoWithoutWritingPreferences() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            #expect(settings.loggingLevel == .info)
            #expect(defaults.object(forKey: SettingsService.loggingLevelKey) == nil)
        }
    }

    @Test(arguments: LoggingLevel.allCases)
    func loggingPreferenceSurvivesServiceRecreation(level: LoggingLevel) throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            // Change away from the initial value so even .info exercises a write.
            settings.loggingLevel = .off
            settings.loggingLevel = level

            let restored = SettingsService(defaults: defaults)
            #expect(restored.loggingLevel == level)
            #expect(defaults.string(forKey: SettingsService.loggingLevelKey) == level.rawValue)
        }
    }

    @Test func unknownPreferenceFallsBackSafely() throws {
        try withDefaults { defaults in
            defaults.set("unsupported-future-level", forKey: SettingsService.loggingLevelKey)
            #expect(SettingsService(defaults: defaults).loggingLevel == .info)
        }
    }

    @Test func malformedPreferenceFallsBackSafely() throws {
        try withDefaults { defaults in
            defaults.set(["invalid"], forKey: SettingsService.loggingLevelKey)
            #expect(SettingsService(defaults: defaults).loggingLevel == .info)
        }
    }

    @Test func viewModelWritesThroughToTheSettingsService() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            let viewModel = SettingsViewModel(settings: settings)
            viewModel.loggingLevel = .error

            #expect(settings.loggingLevel == .error)
            #expect(SettingsService(defaults: defaults).loggingLevel == .error)
        }
    }

    @Test func viewModelReflectsChangesFromTheSharedService() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            let viewModel = SettingsViewModel(settings: settings)
            settings.loggingLevel = .debug
            #expect(viewModel.loggingLevel == .debug)
        }
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "com.local.casefinder.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test func allDefaultsAreReadOnlyAndPreserveTheApprovedDocumentsPresentation() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            #expect(settings.restorePreviousSession && settings.defaultInspectorVisible && settings.defaultShelfVisible)
            #expect(settings.defaultLayout == .verticalSplit && settings.defaultStoragePolicy == .localOnly)
            #expect(settings.defaultViewMode == .list && !settings.defaultShowHiddenFiles && !settings.verifyRegularCopies)
            #expect(settings.defaultHashAlgorithm == .sha256 && settings.defaultSearchMode == .filenames && settings.appearance == .system)
            for key in [SettingsService.Key.restore, SettingsService.Key.layout, SettingsService.Key.policy, SettingsService.Key.view,
                        SettingsService.Key.hidden, SettingsService.Key.verify, SettingsService.Key.hash, SettingsService.Key.search,
                        SettingsService.Key.inspector, SettingsService.Key.shelf, SettingsService.Key.appearance] {
                #expect(defaults.object(forKey: key) == nil)
            }
        }
    }

    @Test func settingsRoundTripAndSharedViewModelWritesThroughEveryPreference() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults), vm = SettingsViewModel(settings: settings)
            vm.restorePreviousSession = false; vm.defaultLayout = .quad
            vm.defaultInspectorVisible = false; vm.defaultShelfVisible = false
            vm.defaultStoragePolicy = .iCloudAllowed; vm.appearance = .dark
            vm.defaultViewMode = .icons; vm.defaultShowHiddenFiles = true
            vm.verifyRegularCopies = true; vm.defaultHashAlgorithm = .sha512; vm.defaultSearchMode = .indexedText
            let restored = SettingsService(defaults: defaults)
            #expect(!restored.restorePreviousSession && restored.defaultLayout == .quad)
            #expect(!restored.defaultInspectorVisible && !restored.defaultShelfVisible)
            #expect(restored.defaultStoragePolicy == .iCloudAllowed && restored.appearance == .dark)
            #expect(restored.defaultViewMode == .icons && restored.defaultShowHiddenFiles)
            #expect(restored.verifyRegularCopies && restored.defaultHashAlgorithm == .sha512 && restored.defaultSearchMode == .indexedText)
            settings.appearance = .light; #expect(vm.appearance == .light)
        }
    }

    @Test func malformedAndFuturePreferencesFallBackWithoutOverwritingThem() throws {
        try withDefaults { defaults in
            for key in [SettingsService.Key.layout, SettingsService.Key.policy, SettingsService.Key.view,
                        SettingsService.Key.hash, SettingsService.Key.search, SettingsService.Key.appearance] {
                defaults.set("future-value", forKey: key)
            }
            defaults.set(2, forKey: SettingsService.Key.hidden)
            defaults.set("false", forKey: SettingsService.Key.restore)
            defaults.set([true], forKey: SettingsService.Key.shelf)
            let settings = SettingsService(defaults: defaults)
            #expect(settings.defaultLayout == .verticalSplit && settings.defaultStoragePolicy == .localOnly)
            #expect(settings.defaultViewMode == .list && settings.defaultHashAlgorithm == .sha256)
            #expect(settings.defaultSearchMode == .filenames && settings.appearance == .system)
            #expect(!settings.defaultShowHiddenFiles && settings.restorePreviousSession && settings.defaultShelfVisible)
            #expect(defaults.string(forKey: SettingsService.Key.layout) == "future-value")
            #expect(defaults.integer(forKey: SettingsService.Key.hidden) == 2)
        }
    }

    @Test func newWorkspaceConsumesDefaultsAndProducesValidIndependentTabs() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            settings.defaultLayout = .quad; settings.defaultViewMode = .gallery; settings.defaultShowHiddenFiles = true
            settings.defaultStoragePolicy = .unrestricted; settings.defaultInspectorVisible = false; settings.defaultShelfVisible = false
            let workspace = settings.makeWorkspace(name: "New")
            #expect(workspace.layout == .quad && workspace.storagePolicy == .unrestricted)
            #expect(!workspace.inspectorVisible && !workspace.shelfVisible)
            #expect(workspace.panes.allSatisfy { $0.tabs.count == 1 && $0.tabs[0].viewMode == .gallery && $0.tabs[0].showHiddenFiles == true && $0.activeTabID == $0.tabs[0].id })
            #expect(Set(workspace.panes.flatMap(\.tabs).map(\.id)).count == 4)
            try WorkspaceArchive(version: 4, workspaces: [workspace], activeWorkspaceID: workspace.id).validate()
        }
    }
}

@MainActor
struct SettingsIntegrationTests {
    @Test func indexManagerUsesTheLastActiveWindowInsteadOfAnUnpresentedPlaceholder() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let settings = SettingsService(defaults: domain.defaults)
        let library = WorkspaceLibrary(store: SettingsTestStore(nil), access: SettingsTestAccess(), settings: settings)
        await library.start()
        let placeholder = WorkspaceViewModel(library: library, window: SavedWindow(workspaceID: UUID()))
        let second = library.addWorkspace(name: "Active Window")
        let window = try #require(library.makeWindow(workspaceID: second.id))
        library.focus(window.id)
        let model = SettingsViewModel(settings: settings, library: library)
        model.openIndexManager()
        #expect(model.selectedIndexWorkspaceID == second.id && model.showsIndexManager)
        #expect(placeholder.activeWorkspaceID != model.selectedIndexWorkspaceID)
        #expect(await library.flush())
    }

    @Test func disablingRestorationPreservesTheCatalogBookmarksEvidenceAndDoesNotEnumerateOldPaths() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let settings = SettingsService(defaults: domain.defaults)
        settings.restorePreviousSession = false; settings.defaultLayout = .onePane
        var retained = Workspace(name: "Retained")
        retained.layout = .quad; retained.panes[0].url = URL(fileURLWithPath: "/synthetic/unavailable")
        let source = EvidenceSource(url: URL(fileURLWithPath: "/synthetic/protected"), aliases: [])
        let bookmark = FolderBookmark(originalURL: URL(fileURLWithPath: "/synthetic"), data: Data([1]))
        let archive = WorkspaceArchive(version: 4, workspaces: [retained], activeWorkspaceID: retained.id, bookmarks: [bookmark], evidenceSources: [source])
        let files = SettingsTestFiles(), access = SettingsTestAccess()
        let library = WorkspaceLibrary(store: SettingsTestStore(archive), access: access, files: { files }, settings: settings)
        await library.start()
        #expect(library.isReady && library.workspaces.contains(retained))
        #expect(library.workspaces.count == 2 && library.windows.count == 1)
        #expect(library.windows[0].workspaceID != retained.id)
        #expect(library.workspaces.last?.layout == .onePane && library.workspaces.last?.panes.allSatisfy { $0.url == nil } == true)
        #expect(library.evidence.sources.first?.url == source.url && access.bookmarks == [bookmark])
        #expect(await files.calls == 0)
        #expect(await library.flush())
    }

    @Test func restoredTabsKeepTheirPresentationWhileNewTabsUseCurrentDefaults() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let settings = SettingsService(defaults: domain.defaults)
        settings.defaultViewMode = .gallery; settings.defaultShowHiddenFiles = true
        let library = WorkspaceLibrary(store: SettingsTestStore(nil), access: SettingsTestAccess(), files: { SettingsTestFiles() }, settings: settings)
        await library.start()
        var saved = Workspace(name: "Saved"); saved.layout = .quad; saved.inspectorVisible = false
        let old = SavedBrowserTab(viewMode: .icons)
        saved.panes[0].tabs = [old]; saved.panes[0].activeTabID = old.id
        let container = await library.container(for: saved)
        #expect(container.layout == .quad && container.activePane.activeTab.viewMode == .icons)
        #expect(!container.activePane.browser.showHiddenFiles)
        container.activePane.addTab()
        #expect(container.activePane.activeTab.viewMode == .gallery && container.activePane.browser.showHiddenFiles)
        #expect(container.activePane.tabs[0].viewMode == .icons && !container.activePane.tabs[0].browser.showHiddenFiles)
        let state = container.activePane.savedState
        let roundTrip = try JSONDecoder().decode(SavedPane.self, from: JSONEncoder().encode(state))
        #expect(roundTrip.tabs[1].showHiddenFiles == true && roundTrip.tabs[0].showHiddenFiles == false)
        #expect(await library.flush())
    }

    @Test func hiddenFilePreferenceChangesRealShallowListingsWithoutReadingContents() async throws {
        let fixture = try BrowserFixture(); defer { fixture.remove() }
        let visible = fixture.root.appendingPathComponent("visible.txt"), hidden = fixture.root.appendingPathComponent(".hidden.txt")
        try Data("visible".utf8).write(to: visible); try Data("hidden".utf8).write(to: hidden)
        let service = FileSystemService()
        #expect(try await service.contents(of: fixture.root).map(\.name) == ["visible.txt"])
        #expect(try await service.contents(of: fixture.root, showHiddenFiles: true).map(\.name).contains(".hidden.txt"))
        #expect(try Data(contentsOf: hidden) == Data("hidden".utf8))
    }

    @Test func centralSearchConsumesItsDefaultWithoutStartingOCROrChangingAdvancedSearch() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let settings = SettingsService(defaults: domain.defaults); settings.defaultSearchMode = .indexedText
        let library = WorkspaceLibrary(store: SettingsTestStore(nil), access: SettingsTestAccess(), files: { SettingsTestFiles() }, settings: settings)
        await library.start()
        let model = WorkspaceViewModel(library: library, window: library.windows[0]); await model.start()
        model.openCentralSearch()
        #expect(model.searchMode == .indexedText && model.indexedSearch != nil && model.indexedSearch?.isBusy == false)
        settings.defaultSearchMode = .filenames; model.openCentralSearch()
        #expect(model.searchMode == .indexedText) // Defaults cannot retarget an already open tool.
        model.closeSearch(); model.openSearch()
        #expect(model.searchMode == .filenames && model.indexedSearch == nil)
        model.closeSearch(); #expect(await library.flush())
    }

    @Test func indexClearCapturesWorkspaceHoldsAdmissionAndOnlyClearsThatPrivateIndex() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let index = SettingsTestIndex()
        let library = WorkspaceLibrary(store: SettingsTestStore(nil), access: SettingsTestAccess(), ocrIndex: index, settings: SettingsService(defaults: domain.defaults))
        await library.start()
        let second = library.addWorkspace(name: "Second")
        let vm = SettingsViewModel(settings: library.settings, library: library)
        vm.selectedIndexWorkspaceID = library.workspaces[0].id
        let original = try #require(vm.selectedIndexWorkspaceID)
        vm.requestIndexClear()
        #expect(library.operationSession.isBusy && library.hasPendingInteraction && vm.indexClearCandidate?.id == original)
        vm.selectedIndexWorkspaceID = second.id
        vm.confirmIndexClear(); await vm.indexClearTask?.value
        #expect(await index.cleared == [original])
        #expect(!library.operationSession.isBusy && !vm.isClearingIndex)
        #expect(library.workspaces.count == 2)
        #expect(await library.flush())
    }

    @Test func indexClearCancelAndFailureReleaseTheLeaseAndKeepRecoverableErrors() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let index = SettingsTestIndex(fail: true)
        let library = WorkspaceLibrary(store: SettingsTestStore(nil), access: SettingsTestAccess(), ocrIndex: index, settings: SettingsService(defaults: domain.defaults))
        await library.start()
        let vm = SettingsViewModel(settings: library.settings, library: library)
        vm.selectedIndexWorkspaceID = library.workspaces[0].id
        vm.requestIndexClear(); vm.cancelIndexClear()
        let cleared = await index.cleared
        #expect(!library.operationSession.isBusy && vm.indexClearCandidate == nil && cleared.isEmpty)
        #expect(library.operationSession.begin())
        #expect(!vm.canOpenIndexManager)
        vm.openIndexManager(); #expect(!vm.showsIndexManager)
        vm.requestIndexClear(); #expect(vm.indexClearCandidate == nil)
        library.operationSession.end()
        #expect(vm.canOpenIndexManager)
        vm.requestIndexClear(); vm.confirmIndexClear(); await vm.indexClearTask?.value
        #expect(vm.indexMessage?.hasPrefix("Không xóa được") == true && !library.operationSession.isBusy)
        #expect(await library.flush())
    }
}

@MainActor
private struct SettingsTestDomain {
    let name: String
    let defaults: UserDefaults
    init() throws {
        name = "com.local.casefinder.tests.settings." + UUID().uuidString
        defaults = try #require(UserDefaults(suiteName: name))
    }
    func remove() { defaults.removePersistentDomain(forName: name) }
}
private actor SettingsTestStore: WorkspaceStoring {
    var archive: WorkspaceArchive?
    init(_ archive: WorkspaceArchive?) { self.archive = archive }
    func load() -> WorkspaceArchive? { archive }
    func save(_ archive: WorkspaceArchive) { self.archive = archive }
}
@MainActor
private final class SettingsTestAccess: WorkspaceAccessProviding {
    let homeDirectory: URL? = nil
    var bookmarks: [FolderBookmark] = []
    var persistenceIssue: String?
    var didChange: (@MainActor () -> Void)?
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
    func restoreBookmarks(_ bookmarks: [FolderBookmark]) { self.bookmarks = bookmarks }
    func restoredURL(for url: URL) -> URL { url }
}
private actor SettingsTestFiles: FileSystemProviding {
    var calls = 0
    func contents(of url: URL) -> [FileItem] { calls += 1; return [] }
}
private actor SettingsTestIndex: OCRIndexing {
    var cleared: [UUID] = []
    let fail: Bool
    init(fail: Bool = false) { self.fail = fail }
    func documents(in workspaceID: UUID) -> [OCRDocumentSummary] { [] }
    func save(_ document: OCRDocument, in workspaceID: UUID) {}
    func search(_ query: String, in workspaceID: UUID) -> OCRSearchResult { OCRSearchResult(hits: [], totalMatches: 0, skippedDocuments: 0, searchedDocuments: 0) }
    func pageText(_ hit: OCRSearchHit, in workspaceID: UUID) -> String { "" }
    func clear(_ workspaceID: UUID) throws {
        if fail { throw CocoaError(.fileWriteNoPermission) }
        cleared.append(workspaceID)
    }
}

struct SettingsCopyVerificationTests {
    @MainActor
    @Test func failedQueueVerificationRetainsActualDestinationAndReleasesAdmission() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("file.txt"), dest = f.root.appendingPathComponent("Destination")
        try Data("source".utf8).write(to: source); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let session = FileOperationSession()
        let manager = TransferManager(session: session)
        let service = CopyVerificationService(base: SettingsCorruptingCopy(), algorithm: .sha256)
        let ids = await manager.enqueue([.copy(source, to: dest)], service: service, conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) })
        await manager.wait(for: ids)
        #expect(manager.tasks[0].status == .failed && manager.tasks[0].actualDestination == dest.appendingPathComponent("file.txt"))
        #expect(manager.tasks[0].detail.contains("retained") && !manager.isActive)
        #expect(!session.isBusy)
        #expect(try Data(contentsOf: source) == Data("source".utf8))
    }

    @MainActor
    @Test func verificationRetainsEvidenceAuthorizationAndNeverDuplicatesIntoProtectedSource() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let protected = f.root.appendingPathComponent("Evidence"), dest = f.root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: protected, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let source = protected.appendingPathComponent("file.txt"); try Data("source".utf8).write(to: source)
        let protection = EvidenceProtection(); protection.replace([EvidenceSource(url: protected, aliases: [protected])])
        let guardService = EvidenceAccessGuard(protection: protection)
        let base = FileOperationsService(authorize: { operation, destination in try await guardService.authorize(operation, destination: destination) })
        let service = CopyVerificationService(base: EvidenceFileOperationsService(service: base, guardService: guardService), algorithm: .sha256)
        guard case .completed = try await service.perform(.copy(source, to: dest), choice: nil, expected: nil) else { Issue.record("Read-only Evidence copy should succeed"); return }
        await #expect(throws: (any Error).self) { try await service.perform(.duplicate(source), choice: nil, expected: nil) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: protected.path) == ["file.txt"])
        #expect(try Data(contentsOf: source) == Data("source".utf8))
    }

    @Test(arguments: HashAlgorithm.allCases)
    func regularCopyAndDuplicateUseRealHashesAndKeepSourceBytes(algorithm: HashAlgorithm) async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("source.bin"), dest = f.root.appendingPathComponent("Destination")
        let bytes = Data(repeating: 97, count: 1_048_579)
        try bytes.write(to: source); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let service = CopyVerificationService(base: FileOperationsService(), algorithm: algorithm)
        guard case let .completed(copied, _) = try await service.perform(.copy(source, to: dest), choice: nil, expected: nil) else { Issue.record("Expected committed verified copy"); return }
        #expect(try Data(contentsOf: #require(copied)) == bytes && Data(contentsOf: source) == bytes)
        guard case let .completed(duplicate, _) = try await service.perform(.duplicate(source), choice: nil, expected: nil) else { Issue.record("Expected verified duplicate"); return }
        #expect(try Data(contentsOf: #require(duplicate)) == bytes)
    }

    @Test func conflictsSkipAndKeepBothStillUseTheActualCommittedDestination() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("file.txt"), dest = f.root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        try Data("new".utf8).write(to: source)
        let old = dest.appendingPathComponent("file.txt"); try Data("old".utf8).write(to: old)
        let service = CopyVerificationService(base: FileOperationsService(), algorithm: .sha256)
        let operation = FileOperation.copy(source, to: dest)
        guard case .conflict = try await service.perform(operation, choice: nil, expected: nil) else { Issue.record("Expected conflict"); return }
        guard case .skipped = try await service.perform(operation, choice: .skip, expected: nil) else { Issue.record("Expected Skip"); return }
        guard case let .completed(actual, _) = try await service.perform(operation, choice: .keepBoth, expected: nil) else { Issue.record("Expected Keep Both"); return }
        #expect(actual?.lastPathComponent == "file copy.txt")
        #expect(try Data(contentsOf: old) == Data("old".utf8))
        #expect(try Data(contentsOf: #require(actual)) == Data("new".utf8))
    }

    @Test func mismatchRetainsTheCommittedCopyAndReportsItUnverified() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("file.txt"), dest = f.root.appendingPathComponent("Destination")
        try Data("original".utf8).write(to: source); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let service = CopyVerificationService(base: SettingsCorruptingCopy(), algorithm: .sha256)
        do {
            _ = try await service.perform(.copy(source, to: dest), choice: nil, expected: nil)
            Issue.record("A corrupted copy must fail verification")
        } catch {
            #expect(error.localizedDescription.contains("retained") && error.localizedDescription.contains("not verified"))
        }
        #expect(try Data(contentsOf: source) == Data("original".utf8))
        #expect(try Data(contentsOf: dest.appendingPathComponent("file.txt")) == Data("corrupted".utf8))
    }

    @Test func cancellationAfterCommitRetainsDestinationAndFailsVerificationVisibly() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("file.txt"), dest = f.root.appendingPathComponent("Destination")
        try Data("original".utf8).write(to: source); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let service = CopyVerificationService(base: FileOperationsService(), algorithm: .sha256, hashes: SettingsCancellingHashes())
        do {
            _ = try await service.perform(.copy(source, to: dest), choice: nil, expected: nil)
            Issue.record("Expected visible incomplete verification")
        } catch {
            #expect(!(error is CancellationError))
            #expect(error.localizedDescription.contains("not verified") && error.localizedDescription.contains("cancelled"))
        }
        #expect(try Data(contentsOf: dest.appendingPathComponent("file.txt")) == Data("original".utf8))
    }

    @Test func directoryCopiesKeepExistingSemanticsWithoutAClaimOfVerifiedTreeContents() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("Folder"), dest = f.root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        try Data("child".utf8).write(to: source.appendingPathComponent("child"))
        let hashes = SettingsCancellingHashes()
        let service = CopyVerificationService(base: FileOperationsService(), algorithm: .sha256, hashes: hashes)
        guard case .completed = try await service.perform(.copy(source, to: dest), choice: nil, expected: nil) else { Issue.record("Expected ordinary folder copy"); return }
        #expect(await hashes.calls == 0)
        #expect(try Data(contentsOf: dest.appendingPathComponent("Folder/child")) == Data("child".utf8))
    }

    @MainActor
    @Test func queueReportsSuccessfulVerificationWithoutChangingConcurrencyOrMoveSemantics() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("file.txt"), dest = f.root.appendingPathComponent("Destination")
        try Data("original".utf8).write(to: source); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let manager = TransferManager(session: FileOperationSession())
        let service = CopyVerificationService(base: FileOperationsService(), algorithm: .sha256)
        let ids = await manager.enqueue([.copy(source, to: dest)], service: service, conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) })
        await manager.wait(for: ids)
        #expect(manager.maximumConcurrentTransfers == 2)
        #expect(manager.tasks[0].status == .completed && manager.tasks[0].detail == "Completed; copy hash matched")
        #expect(manager.tasks[0].actualDestination?.lastPathComponent == "file.txt")
        let moved = f.root.appendingPathComponent("move.txt"); try Data("move".utf8).write(to: moved)
        guard case .completed = try await service.perform(.move(moved, to: dest), choice: nil, expected: nil) else { Issue.record("Expected unchanged Move"); return }
        #expect(!FileManager.default.fileExists(atPath: moved.path))
    }
}
private actor SettingsCorruptingCopy: FileOperationsProviding {
    let base = FileOperationsService()
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        let result = try await base.perform(operation, choice: choice, expected: expected)
        if case let .completed(destination, _) = result, let destination { try Data("corrupted".utf8).write(to: destination) }
        return result
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) -> DropAction { .copy }
}
private actor SettingsCancellingHashes: HashProviding {
    var calls = 0
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        calls += 1
        if calls == 2 { throw CancellationError() }
        return try await HashService().hash(url, algorithm: algorithm, progress: progress)
    }
}
