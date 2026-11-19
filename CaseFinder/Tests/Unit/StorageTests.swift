import AppKit
import Testing
@testable import CaseFinder

@MainActor
struct StorageTests {
    let root = URL(fileURLWithPath: "/Volumes/Synthetic Disk", isDirectory: true)

    @Test func volumeKindsUseReportedMetadataAndPathsUseComponentBoundaries() {
        let external = StorageVolume(url: root, name: "Synthetic Disk", isInternal: false, isLocal: true, isRemovable: false, isEjectable: true)
        #expect(external.detail == "External volume") // External SSDs need not report removable media.
        #expect(StorageVolume(url: root, name: "Share", isInternal: nil, isLocal: false, isRemovable: nil, isEjectable: nil).detail == "Network volume")
        #expect(StorageVolume(url: root, name: "Unknown", isInternal: nil, isLocal: nil, isRemovable: nil, isEjectable: nil).detail == "Mounted volume")
        #expect(storageContains(root, root.appendingPathComponent("Documents/a.txt")))
        #expect(!storageContains(root, URL(fileURLWithPath: root.path + " 2/a.txt")))
        #expect(!storageContains(root, URL(string: "https://example.invalid") ?? root))
    }

    @Test func snapshotMountUnmountAndRemountRetainUnavailableRootUntilMounted() async {
        let provider = TestVolumes()
        let model = VolumeService(provider: provider)
        let volume = StorageVolume(url: root, name: "Disk", isInternal: false, isLocal: true, isRemovable: true, isEjectable: true)
        await provider.set([volume])
        await model.refresh()
        #expect(model.volumes == [volume])
        var removed: URL?
        model.didUnmount = { removed = $0 }
        await provider.set([])
        model.receive(NSWorkspace.didUnmountNotification, url: URL(fileURLWithPath: root.path, isDirectory: false))
        #expect(removed == root)
        #expect(model.volumes.isEmpty)
        #expect(model.unavailableVolume(containing: root.appendingPathComponent("folder")) == root)
        await model.refresh()
        #expect(model.unavailableRoots == [root])
        await provider.set([volume])
        await model.refresh()
        #expect(model.volumes == [volume])
        #expect(model.unavailableRoots.isEmpty)
    }

    @Test func failedSnapshotPreservesPriorListAndExposesRetry() async {
        let provider = TestVolumes()
        let model = VolumeService(provider: provider)
        await provider.set([StorageVolume(url: root, name: "Disk", isInternal: false, isLocal: true, isRemovable: true, isEjectable: true)])
        await model.refresh()
        await provider.setFailure(true)
        await model.refresh()
        #expect(model.volumes.count == 1)
        #expect(model.failure != nil)
        #expect(!model.isRefreshing)
        await provider.setFailure(false)
        await model.refresh()
        #expect(model.failure == nil)
    }

    @Test func nativeSnapshotContainsRealMountsWithoutInventedHardwareTypes() async throws {
        let volumes = try await MountedVolumeService().mountedVolumes()
        #expect(!volumes.isEmpty)
        #expect(volumes.allSatisfy { $0.url.isFileURL && !$0.name.isEmpty })
        #expect(Set(volumes.map(\.id)).count == volumes.count)
    }

    @Test func unmountClearsStaleRowsButRetainsPathHistoryAndDraftUntilExplicitRetry() async {
        let access = StorageAccess()
        let provider = TestVolumes()
        let volumes = VolumeService(provider: provider)
        let folder = root.appendingPathComponent("Folder", isDirectory: true)
        let file = folder.appendingPathComponent("original.txt")
        let browser = FileBrowserViewModel(files: StorageFiles(items: [storageItem(file)]), access: access, opener: StorageOpener(),
                                           unavailableVolume: { volumes.unavailableVolume(containing: $0) })
        await browser.navigate(to: URL(fileURLWithPath: "/synthetic/local"))
        await browser.navigate(to: folder)
        browser.pathText = "/unfinished/draft"
        browser.selection = [file]
        browser.storageDidUnmount(root)
        volumes.receive(NSWorkspace.didUnmountNotification, url: root)
        #expect(browser.currentURL == folder)
        #expect(browser.savedState.url == folder)
        #expect(browser.backHistory.count == 1)
        #expect(browser.pathText == "/unfinished/draft")
        #expect(browser.items.isEmpty && browser.selection.isEmpty)
        #expect(browser.failure?.title == "Volume disconnected")
        await browser.retryLocation()
        #expect(browser.items.isEmpty)
        // The returning mounted snapshot permits an explicit Retry without rewriting history.
        let mounted = StorageVolume(url: root, name: "Disk", isInternal: false, isLocal: true, isRemovable: true, isEjectable: true)
        await provider.set([mounted])
        await volumes.refresh()
        await browser.retryLocation()
        #expect(browser.items.count == 1)
        #expect(browser.backHistory.count == 1)
        #expect(browser.unavailableVolumeURL == nil)
    }

    @Test func unmountDuringPendingNavigationRejectsEvenUncooperativeLateResult() async {
        let files = HeldStorageFiles()
        let browser = FileBrowserViewModel(files: files, access: StorageAccess(), opener: StorageOpener())
        let folder = root.appendingPathComponent("Pending")
        let task = Task { await browser.navigate(to: folder) }
        for await _ in files.started.prefix(1) { }
        browser.storageDidUnmount(root)
        #expect(!browser.isLoading)
        await files.release()
        await task.value
        #expect(browser.currentURL == nil)
        #expect(browser.items.isEmpty)
        #expect(browser.failure?.title == "Volume disconnected")
    }

    @Test func unrelatedUnmountDoesNotClearLocalSelectionOrError() async {
        let file = URL(fileURLWithPath: "/synthetic/local/a.txt")
        let browser = FileBrowserViewModel(files: StorageFiles(items: [storageItem(file)]), access: StorageAccess(), opener: StorageOpener())
        await browser.navigate(to: file.deletingLastPathComponent())
        browser.selection = [file]
        browser.failure = BrowserFailure(title: "Keep", reason: "Keep", url: file)
        browser.storageDidUnmount(root)
        #expect(browser.items.count == 1 && browser.selection == [file])
        #expect(browser.failure?.title == "Keep")
    }

    @Test func unmountStopsSuspendedBatchReleasesGateAndKeepsCutIntent() async {
        let access = StorageAccess()
        let browser = FileBrowserViewModel(files: StorageFiles(), access: access, opener: StorageOpener())
        await browser.navigate(to: URL(fileURLWithPath: "/synthetic/local"))
        let service = SuspendedStorageOperations()
        let session = FileOperationSession()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboard = FileClipboardService(pasteboard: board)
        let sources = [root.appendingPathComponent("a"), root.appendingPathComponent("b")]
        clipboard.write(sources, cut: true)
        let operations = FileOperationsViewModel(browser: browser, service: service, access: access, clipboard: clipboard, session: session)
        let task = Task { await operations.paste() }
        for await _ in service.started.prefix(1) { }
        operations.storageDidUnmount(root)
        await task.value
        #expect(await service.calls == 1)
        #expect(!operations.isBusy && !session.isBusy && !browser.operationsInProgress)
        #expect(browser.failure?.title == "Volume disconnected")
        #expect(operations.status.contains("stopped after an error"))
        #expect(clipboard.read().urls == sources && clipboard.read().isCut)
    }

    @Test func disconnectedSourceOrDestinationIsRejectedBeforeMutationOrDropPlanning() async throws {
        let access = StorageAccess()
        let browser = FileBrowserViewModel(files: StorageFiles(), access: access, opener: StorageOpener())
        let service = SuspendedStorageOperations()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let operations = FileOperationsViewModel(browser: browser, service: service, access: access,
            clipboard: FileClipboardService(pasteboard: board), unavailableVolume: { storageContains(root, $0) ? root : nil })
        await operations.run([.newFolder(root, name: "Never Created")])
        #expect(await service.calls == 0)
        #expect(browser.failure != nil)
        await #expect(throws: BrowserFailure.self) { try await operations.previewDrop([URL(fileURLWithPath: "/synthetic/file")], to: root, forceCopy: false) }
    }

    @Test func olderMountedSnapshotCannotUndoAnUnmount() async {
        let volume = StorageVolume(url: root, name: "Disk", isInternal: false, isLocal: true, isRemovable: true, isEjectable: true)
        let provider = HeldVolumes(volume: volume)
        let model = VolumeService(provider: provider)
        let old = Task { await model.refresh() }
        for await _ in provider.started.prefix(1) { }
        model.receive(NSWorkspace.didUnmountNotification, url: root)
        await model.refresh()
        await provider.release()
        await old.value
        #expect(model.volumes.isEmpty)
        #expect(model.unavailableRoots == [root])
    }

    @Test func notificationObservationUsesWorkspaceEventNamesAndReleasesItsOwner() async throws {
        let center = NotificationCenter()
        var model: VolumeService? = VolumeService(provider: TestVolumes())
        weak var weakModel = model
        await model?.start(center: center)
        var removed: URL?
        model?.didUnmount = { removed = $0 }
        center.post(name: NSWorkspace.didUnmountNotification, object: nil, userInfo: [NSWorkspace.volumeURLUserInfoKey: root])
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while removed == nil, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(removed == root)
        await model?.refresh()
        try await Task.sleep(for: .milliseconds(10))
        model = nil
        #expect(weakModel == nil)
        weakModel = nil
        center.post(name: NSWorkspace.didMountNotification, object: nil, userInfo: [NSWorkspace.volumeURLUserInfoKey: root])
    }

    @Test func unmountDismissesPendingConflictWithoutReplayingWork() async throws {
        let browser = FileBrowserViewModel(files: StorageFiles(), access: StorageAccess(), opener: StorageOpener())
        let service = ConflictStorageOperations(destination: root.appendingPathComponent("conflict"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let session = FileOperationSession()
        let operations = FileOperationsViewModel(browser: browser, service: service, access: StorageAccess(),
            clipboard: FileClipboardService(pasteboard: board), session: session)
        let task = Task { await operations.run([.copy(URL(fileURLWithPath: "/synthetic/source"), to: root)]) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while operations.conflict == nil, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(operations.conflict != nil)
        operations.storageDidUnmount(root)
        await task.value
        #expect(operations.conflict == nil && !session.isBusy)
        #expect(await service.calls == 1)
        #expect(browser.failure?.title == "Volume disconnected")
    }

    @Test func libraryInvalidatesTwoWindowsHiddenPanesAndInactiveWorkspacesWithoutLosingSavedPaths() async {
        let file = root.appendingPathComponent("original.txt")
        let store = StorageArchive()
        let storage = VolumeService(provider: TestVolumes())
        let library = WorkspaceLibrary(store: store, files: { StorageFiles(items: [storageItem(file)]) }, storage: storage)
        let first = WorkspaceViewModel(library: library, window: library.windows[0])
        await first.start()
        let secondWorkspace = library.addWorkspace(name: "Second")
        guard let record = library.makeWindow(workspaceID: secondWorkspace.id) else { Issue.record("Expected second window"); return }
        let second = WorkspaceViewModel(library: library, window: record)
        await second.start()
        let inactiveWorkspace = library.addWorkspace(name: "Inactive")
        let inactive = await library.container(for: inactiveWorkspace)
        let browsers = [first.panes.panes[0].browser, first.panes.panes[3].browser, second.panes.panes[0].browser, inactive.panes[2].browser]
        for browser in browsers { await browser.navigate(to: root); browser.selection = [file] }
        storage.receive(NSWorkspace.didUnmountNotification, url: root)
        for browser in browsers {
            #expect(browser.items.isEmpty && browser.selection.isEmpty)
            #expect(browser.savedState.url == root)
            #expect(browser.unavailableVolumeURL == root)
        }
        #expect(await library.flush())
        let saved = await store.archive
        #expect(saved?.workspaces.first { $0.id == first.activeWorkspaceID }?.panes[3].url == root)
        #expect(saved?.workspaces.first { $0.id == secondWorkspace.id }?.panes[0].url == root)
        #expect(saved?.workspaces.first { $0.id == inactiveWorkspace.id }?.panes[2].url == root)
    }

    @Test func iCloudSourceUsesGrantOrActualNativeSelectionAndCancelPreservesState() async {
        let access = StorageAccess()
        let browser = FileBrowserViewModel(files: StorageFiles(), access: access, opener: StorageOpener())
        let local = URL(fileURLWithPath: "/synthetic/local")
        await browser.navigate(to: local)
        await browser.openICloudDrive()
        #expect(access.hint == browser.iCloudDriveHint)
        #expect(browser.currentURL == local)
        access.selected = root // Native panel's actual selection wins over the location hint.
        await browser.openICloudDrive()
        #expect(browser.currentURL == root)
        access.granted = true
        await browser.openStorage(local)
        #expect(browser.currentURL == local)
    }
}

private actor TestVolumes: VolumeProviding {
    var values: [StorageVolume] = []
    var fails = false
    func set(_ values: [StorageVolume]) { self.values = values }
    func setFailure(_ value: Bool) { fails = value }
    func mountedVolumes() throws -> [StorageVolume] { if fails { throw CocoaError(.fileReadUnknown) }; return values }
}
private actor StorageFiles: FileSystemProviding {
    let items: [FileItem]
    init(items: [FileItem] = []) { self.items = items }
    func contents(of url: URL) -> [FileItem] { items }
}
private actor HeldStorageFiles: FileSystemProviding {
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<[FileItem], Never>?
    init() { (started, signal) = AsyncStream.makeStream() }
    func contents(of url: URL) async -> [FileItem] { await withCheckedContinuation { continuation = $0; signal.yield(()) } }
    func release() { continuation?.resume(returning: []); continuation = nil }
}
private actor SuspendedStorageOperations: FileOperationsProviding {
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private(set) var calls = 0
    init() { (started, signal) = AsyncStream.makeStream() }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        calls += 1; signal.yield(())
        try await Task.sleep(for: .seconds(30))
        return .completed(destination: nil, replacedItemInTrash: nil)
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) -> DropAction { .copy }
}
@MainActor private final class StorageAccess: FolderAccessProviding {
    let homeDirectory: URL? = URL(fileURLWithPath: "/synthetic/home")
    var selected: URL?
    var hint: URL?
    var granted = false
    func hasGrant(for url: URL) -> Bool { granted }
    func chooseFolder(startingAt url: URL?) -> URL? { hint = url; return selected }
}
@MainActor private final class StorageOpener: FileOpening { func open(_ url: URL) {} }
private func storageItem(_ url: URL) -> FileItem {
    FileItem(url: url, name: url.lastPathComponent, fileExtension: nil, isDirectory: false, size: 3, creationDate: nil,
             modificationDate: nil, contentType: nil, isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: false)
}

private actor HeldVolumes: VolumeProviding {
    let volume: StorageVolume
    var calls = 0
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<[StorageVolume], Never>?
    init(volume: StorageVolume) { self.volume = volume; (started, signal) = AsyncStream.makeStream() }
    func mountedVolumes() async -> [StorageVolume] {
        calls += 1
        if calls == 1 { return await withCheckedContinuation { continuation = $0; signal.yield(()) } }
        return []
    }
    func release() { continuation?.resume(returning: [volume]); continuation = nil }
}
private actor ConflictStorageOperations: FileOperationsProviding {
    let destination: URL
    private(set) var calls = 0
    init(destination: URL) { self.destination = destination }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) -> FileOperationResult {
        calls += 1
        return .conflict(FileConflict(destination: destination, stamp: FileEntryStamp(device: 1, inode: 1, size: 1,
            modifiedSeconds: 1, modifiedNanoseconds: 0, changedSeconds: 1, changedNanoseconds: 0), canReplace: true))
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) -> DropAction { .copy }
}
private actor StorageArchive: WorkspaceStoring {
    var archive: WorkspaceArchive?
    func load() -> WorkspaceArchive? { nil }
    func save(_ archive: WorkspaceArchive) { self.archive = archive }
}
