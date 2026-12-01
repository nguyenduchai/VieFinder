import Foundation
import Testing
@testable import VieFinder

@MainActor
struct SettingsTests {
    @Test func firstLaunchWritesNoPreferencesAndLogsAtTheFixedInfoThreshold() throws {
        try withDefaults { defaults in
            _ = SettingsService(defaults: defaults)
            #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.hasPrefix("general.") && !$0.hasPrefix("workspace.") })
            #expect(LoggingService.threshold == .info)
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
            #expect(settings.appearance == .system && settings.activityRetentionDays == 90)
            for key in [SettingsService.Key.restore, SettingsService.Key.layout, SettingsService.Key.policy, SettingsService.Key.view,
                        SettingsService.Key.hidden, SettingsService.Key.verify, SettingsService.Key.activityRetention,
                        SettingsService.Key.inspector, SettingsService.Key.shelf, SettingsService.Key.appearance] {
                #expect(defaults.object(forKey: key) == nil)
            }
        }
    }

    @Test func settingsRoundTripAndSharedViewModelWritesThroughEveryPreference() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults), vm = SettingsViewModel(settings: settings)
            vm.restorePreviousSession = false; vm.defaultLayout = .horizontalSplit
            vm.defaultInspectorVisible = false; vm.defaultShelfVisible = false
            vm.defaultStoragePolicy = .iCloudAllowed; vm.appearance = .dark
            vm.defaultViewMode = .icons; vm.defaultShowHiddenFiles = true
            vm.verifyRegularCopies = true
            let restored = SettingsService(defaults: defaults)
            #expect(!restored.restorePreviousSession && restored.defaultLayout == .horizontalSplit)
            #expect(!restored.defaultInspectorVisible && !restored.defaultShelfVisible)
            #expect(restored.defaultStoragePolicy == .iCloudAllowed && restored.appearance == .dark)
            #expect(restored.defaultViewMode == .icons && restored.defaultShowHiddenFiles)
            #expect(restored.verifyRegularCopies)
            settings.appearance = .light; #expect(vm.appearance == .light)
        }
    }

    @Test func malformedAndFuturePreferencesFallBackWithoutOverwritingThem() throws {
        try withDefaults { defaults in
            for key in [SettingsService.Key.layout, SettingsService.Key.policy, SettingsService.Key.view, SettingsService.Key.appearance] {
                defaults.set("future-value", forKey: key)
            }
            defaults.set(2, forKey: SettingsService.Key.hidden)
            defaults.set("false", forKey: SettingsService.Key.restore)
            defaults.set([true], forKey: SettingsService.Key.shelf)
            let settings = SettingsService(defaults: defaults)
            #expect(settings.defaultLayout == .verticalSplit && settings.defaultStoragePolicy == .localOnly)
            #expect(settings.defaultViewMode == .list && settings.appearance == .system)
            #expect(!settings.defaultShowHiddenFiles && settings.restorePreviousSession && settings.defaultShelfVisible)
            #expect(defaults.string(forKey: SettingsService.Key.layout) == "future-value")
            #expect(defaults.integer(forKey: SettingsService.Key.hidden) == 2)
        }
    }

    @Test func newWorkspaceConsumesDefaultsAndProducesValidPanes() throws {
        try withDefaults { defaults in
            let settings = SettingsService(defaults: defaults)
            settings.defaultLayout = .horizontalSplit; settings.defaultViewMode = .columns; settings.defaultShowHiddenFiles = true
            settings.defaultStoragePolicy = .unrestricted; settings.defaultInspectorVisible = false; settings.defaultShelfVisible = false
            let workspace = settings.makeWorkspace(name: "New")
            #expect(workspace.layout == .horizontalSplit && workspace.storagePolicy == .unrestricted)
            #expect(!workspace.inspectorVisible && !workspace.shelfVisible)
            #expect(workspace.panes.allSatisfy { $0.tabs.count == 1 && $0.tabs[0].viewMode == .columns && $0.tabs[0].showHiddenFiles == true && $0.activeTabID == $0.tabs[0].id })
            #expect(Set(workspace.panes.flatMap(\.tabs).map(\.id)).count == 4)
            try WorkspaceArchive(version: WorkspaceArchive.currentVersion, workspaces: [workspace], activeWorkspaceID: workspace.id).validate()
        }
    }
}

@MainActor
struct SettingsIntegrationTests {
    @Test func disablingRestorationPreservesTheCatalogBookmarksEvidenceAndDoesNotEnumerateOldPaths() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let settings = SettingsService(defaults: domain.defaults)
        settings.restorePreviousSession = false; settings.defaultLayout = .onePane
        var retained = Workspace(name: "Retained")
        retained.layout = .horizontalSplit; retained.panes[0].url = URL(fileURLWithPath: "/synthetic/unavailable")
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

    @Test func restoredPanesKeepTheirPresentationWhileNewWorkspacesUseCurrentDefaults() async throws {
        let domain = try SettingsTestDomain(); defer { domain.remove() }
        let settings = SettingsService(defaults: domain.defaults)
        settings.defaultViewMode = .columns; settings.defaultShowHiddenFiles = true
        let library = WorkspaceLibrary(store: SettingsTestStore(nil), access: SettingsTestAccess(), files: { SettingsTestFiles() }, settings: settings)
        await library.start()
        var saved = Workspace(name: "Saved"); saved.layout = .horizontalSplit; saved.inspectorVisible = false
        let old = SavedBrowserTab(viewMode: .icons)
        saved.panes[0].tabs = [old]; saved.panes[0].activeTabID = old.id
        let container = await library.container(for: saved)
        #expect(container.layout == .horizontalSplit && container.activePane.activeTab.viewMode == .icons)
        #expect(!container.activePane.browser.showHiddenFiles)
        // A pane saved without its own view settings uses the default view.
        #expect(container.panes[1].activeTab.viewMode == .columns)
        let state = container.activePane.savedState
        let roundTrip = try JSONDecoder().decode(SavedPane.self, from: JSONEncoder().encode(state))
        #expect(roundTrip.tabs.count == 1 && roundTrip.tabs[0].viewMode == .icons && roundTrip.tabs[0].showHiddenFiles == false)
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
