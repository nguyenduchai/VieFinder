import AppKit
import Observation

/// One catalog, permission owner and serial writer for the entire application.
/// Window models own presentation; a Workspace can be presented by only one window.
@MainActor
@Observable
final class WorkspaceLibrary {
    let settings: SettingsService
    private let store: any WorkspaceStoring
    let access: any WorkspaceAccessProviding
    private let files: @MainActor () -> any FileSystemProviding
    private let operations: any FileOperationsProviding
    private let opener: any FileOpening
    private let clipboard: FileClipboardService
    let storage: VolumeService
    let operationSession: FileOperationSession
    let transfers: TransferManager
    let evidence: EvidenceProtection
    let evidenceGuard: EvidenceAccessGuard
    let ocrIndex: any OCRIndexing
    let activity: ActivityJournal
    private var containers: [UUID: PaneContainerViewModel] = [:]
    private var restoringContainers: Set<UUID> = []
    private var models: [UUID: WeakWorkspaceWindow] = [:]
    private var saveTask: Task<Void, Never>?
    private var pendingArchive: WorkspaceArchive?
    private var dirty = false
    private(set) var workspaces: [Workspace]
    private(set) var windows: [SavedWindow]
    private(set) var activeWindowID: UUID?
    private var lastWorkspaceID: UUID
    private(set) var isReady = false
    private(set) var isRestoring = false
    private(set) var loadFailure: String?
    private(set) var saveFailure: String?
    private(set) var accessIssue: String?
    var isTerminating = false
    var showWindow: (@MainActor (UUID) -> Void)?
    var openWorkspaceWindow: (@MainActor (UUID) -> Void)?
    var retryLoadWindows: (@MainActor () async -> Void)?

    var liveModels: [WorkspaceViewModel] { models.values.compactMap(\.value) }
    var hasPendingInteraction: Bool {
        operationSession.isBusy || isRestoring || liveModels.contains { !$0.canClose }
    }

    init(store: any WorkspaceStoring = WorkspaceStore(url: WorkspaceStore.defaultURL),
         access: any WorkspaceAccessProviding = FolderAccessService(),
         files: @escaping @MainActor () -> any FileSystemProviding = { FileSystemService() },
         operations: (any FileOperationsProviding)? = nil,
         storage: VolumeService = VolumeService(),
         opener: any FileOpening = FileOpeningService(), clipboard: FileClipboardService = FileClipboardService(),
         ocrIndex: any OCRIndexing = OCRIndexStore(), settings: SettingsService = SettingsService(),
         activity: ActivityJournal? = nil) {
        self.settings = settings
        self.activity = activity ?? ActivityJournal(url: ActivityJournal.defaultURL, retentionDays: settings.activityRetentionDays)
        let session = FileOperationSession()
        operationSession = session; transfers = TransferManager(session: session)
        self.storage = storage; self.ocrIndex = ocrIndex
        self.store = store; self.access = access; self.files = files
        let evidence = EvidenceProtection()
        let evidenceGuard = EvidenceAccessGuard(protection: evidence)
        self.evidence = evidence; self.evidenceGuard = evidenceGuard
        let base = operations ?? FileOperationsService(authorize: { operation, destination in
            try await evidenceGuard.authorize(operation, destination: destination)
        })
        self.operations = EvidenceFileOperationsService(service: base, guardService: evidenceGuard); self.opener = opener; self.clipboard = clipboard
        let initial = settings.makeWorkspace(name: String(localized: "Workspace"))
        let window = SavedWindow(workspaceID: initial.id)
        workspaces = [initial]; windows = [window]; lastWorkspaceID = initial.id; activeWindowID = window.id
        storage.didUnmount = { [weak self] root in
            guard let self else { return }
            transfers.storageDidUnmount(root)
            for model in liveModels {
                model.comparison?.storageDidUnmount(root)
                model.duplicateFinder?.storageDidUnmount(root)
                model.batchRename?.storageDidUnmount(root)
                model.fileSearch?.storageDidUnmount(root)
                model.indexedSearch?.storageDidUnmount(root)
                model.ocr?.storageDidUnmount(root)
                model.documentTools?.storageDidUnmount(root)
            }
            for container in containers.values {
                for tab in container.allTabs {
                    tab.operations.storageDidUnmount(root)
                    tab.browser.storageDidUnmount(root)
                }
            }
        }
        access.didChange = { [weak self] in
            guard let self else { return }
            accessIssue = self.access.persistenceIssue
            changed()
        }
    }

    func start() async {
        guard !isRestoring, !isReady else { return }
        isRestoring = true; loadFailure = nil
        await storage.start()
        await activity.load()
        do {
            if let archive = try await store.load() {
                workspaces = archive.workspaces; lastWorkspaceID = archive.activeWorkspaceID
                windows = archive.windows.isEmpty ? [SavedWindow(workspaceID: archive.activeWorkspaceID)] : archive.windows
                activeWindowID = archive.activeWindowID ?? windows.first?.id
                await access.restoreBookmarks(archive.bookmarks)
                evidence.replace(archive.evidenceSources.map { source in
                    var source = source
                    let relocated = access.restoredURL(for: source.url)
                    if !source.aliases.contains(relocated) { source.aliases.append(relocated) }
                    return source
                })
                if !settings.restorePreviousSession {
                    // Retain every saved Workspace/grant/protected source. Only
                    // the launch presentation changes; old folders are not listed.
                    let fresh = createWorkspace()
                    let window = SavedWindow(workspaceID: fresh.id)
                    windows = [window]; activeWindowID = window.id; lastWorkspaceID = fresh.id
                }
            }
            accessIssue = access.persistenceIssue
            isReady = true
        } catch { loadFailure = error.localizedDescription }
        isRestoring = false
        if isReady { changed() }
    }

    func register(_ model: WorkspaceViewModel) {
        models = models.filter { $0.value.value != nil && $0.value.value !== model }
        models[model.id] = WeakWorkspaceWindow(model)
    }
    func discardPresentationModels() { models.removeAll() }
    func owner(of workspaceID: UUID) -> SavedWindow? { windows.first { $0.workspaceID == workspaceID } }

    func focus(_ id: UUID) {
        guard let window = windows.first(where: { $0.id == id }), activeWindowID != id else { return }
        activeWindowID = id; lastWorkspaceID = window.workspaceID; changed()
    }

    func createWorkspace() -> Workspace {
        var name = String(localized: "Untitled Workspace"), suffix = 2
        while workspaces.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            name = String(localized: "Untitled Workspace \(suffix)"); suffix += 1
        }
        return addWorkspace(name: name)
    }

    @discardableResult func addWorkspace(name: String) -> Workspace {
        let workspace = settings.makeWorkspace(name: name)
        workspaces.append(workspace)
        return workspace
    }

    func rename(_ id: UUID, name: String) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        workspaces[index].name = name; workspaces[index].modifiedAt = Date(); changed()
    }

    func removeWorkspace(_ id: UUID) {
        workspaces.removeAll { $0.id == id }; containers[id] = nil
        if workspaces.isEmpty { workspaces = [settings.makeWorkspace(name: String(localized: "Workspace"))] }
        if lastWorkspaceID == id { lastWorkspaceID = workspaces[0].id }
    }

    func makeWindow(workspaceID requested: UUID? = nil) -> SavedWindow? {
        guard isReady, !isTerminating, !hasPendingInteraction else { return nil }
        let workspace: Workspace
        if let requested {
            guard let existing = workspaces.first(where: { $0.id == requested }) else { return nil }
            if let owner = owner(of: requested) { showWindow?(owner.id); return nil }
            workspace = existing
        } else {
            workspace = workspaces.first { owner(of: $0.id) == nil } ?? createWorkspace()
        }
        let window = SavedWindow(workspaceID: workspace.id)
        windows.append(window); activeWindowID = window.id; lastWorkspaceID = workspace.id
        changed()
        return window
    }

    func select(_ workspaceID: UUID, in windowID: UUID) {
        guard workspaces.contains(where: { $0.id == workspaceID }),
              owner(of: workspaceID).map({ $0.id == windowID }) ?? true,
              let index = windows.firstIndex(where: { $0.id == windowID }) else { return }
        windows[index].workspaceID = workspaceID; lastWorkspaceID = workspaceID; changed()
    }

    func updateFrame(_ frame: CGRect, for id: UUID) {
        let value = WindowFrame(frame)
        guard value.isValid, let index = windows.firstIndex(where: { $0.id == id }), windows[index].frame != value else { return }
        windows[index].frame = value; changed()
    }

    func updateSidebar(_ visible: Bool, for id: UUID) {
        guard let index = windows.firstIndex(where: { $0.id == id }), windows[index].sidebarVisible != visible else { return }
        windows[index].sidebarVisible = visible; changed()
    }

    func closeWindow(_ id: UUID) {
        guard let model = models[id]?.value, model.canClose, !isTerminating else { return }
        changed(); model.isClosed = true
        windows.removeAll { $0.id == id }; models[id] = nil
        if activeWindowID == id { activeWindowID = windows.last?.id }
        changed()
    }

    func placeholder() -> PaneContainerViewModel {
        PaneContainerViewModel(files: files, access: access, opener: opener, operations: operations,
                               clipboard: clipboard, session: operationSession, evidence: evidence, evidenceGuard: evidenceGuard, allowsOperations: { false })
    }

    func container(for workspace: Workspace) async -> PaneContainerViewModel {
        if let existing = containers[workspace.id] { return existing }
        let windowAccess = WindowFolderAccess(access: access) { [weak self] in
            guard let self, let id = owner(of: workspace.id)?.id else { return nil }
            return models[id]?.value?.nativeWindow
        }
        let container = PaneContainerViewModel(files: files, access: windowAccess, opener: opener,
            operations: operations, clipboard: clipboard, workspace: workspace, session: operationSession, transfers: transfers, settings: settings, evidence: evidence, evidenceGuard: evidenceGuard,
            nativeWindow: { [weak self] in self?.liveModels.first { $0.activeWorkspaceID == workspace.id }?.nativeWindow },
            unavailableVolume: { [weak self] in self?.storage.unavailableVolume(containing: $0) },
            allowsOperations: { [weak self] in
                guard let self, let id = owner(of: workspace.id)?.id, let model = models[id]?.value else { return false }
                return model.allowsInteraction && !liveModels.contains { $0.hasPendingFileDialog }
            })
        let configure: @MainActor (FilePaneTabViewModel) -> Void = { [weak self] tab in
            tab.operations.didEnqueueTransfers = { [weak self] in self?.setTransferQueueVisible(true, for: workspace.id) }
            tab.operations.markEvidenceAction = { [weak self] url in try await self?.markEvidence(url) }
            tab.operations.activity = self?.activity
            tab.operations.activityWorkspaceID = workspace.id
        }
        container.didCreateTab = configure
        container.allTabs.forEach(configure)
        restoringContainers.insert(workspace.id)
        defer { restoringContainers.remove(workspace.id) }
        containers[workspace.id] = container
        for (pane, saved) in zip(container.panes, workspace.panes) {
            var restored = saved
            restored.url = saved.url.map(access.restoredURL)
            restored.backHistory = saved.backHistory.map(access.restoredURL)
            restored.forwardHistory = saved.forwardHistory.map(access.restoredURL)
            restored.tabs = saved.tabs.map { value in
                var tab = value; tab.url = value.url.map(access.restoredURL)
                tab.backHistory = value.backHistory.map(access.restoredURL)
                tab.forwardHistory = value.forwardHistory.map(access.restoredURL)
                return tab
            }
            await pane.restore(restored)
        }
        container.didChange = { [weak self] in self?.changed() }
        container.didFinishOperations = { [weak self] operations in
            guard let self else { return }
            for (id, other) in containers where id != workspace.id { await other.refreshOtherPanes(after: operations) }
        }
        return container
    }

    func setTransferQueueVisible(_ visible: Bool, for id: UUID) {
        if visible { for model in liveModels where model.activeWorkspaceID == id { model.drawer = .transfers } }
        guard isReady, !isTerminating, let index = workspaces.firstIndex(where: { $0.id == id }),
              workspaces[index].transferQueueVisible != visible else { return }
        workspaces[index].transferQueueVisible = visible
        workspaces[index].modifiedAt = Date()
        changed()
    }

    func setShelfVisible(_ visible: Bool, for id: UUID) {
        guard isReady, !isTerminating, let index = workspaces.firstIndex(where: { $0.id == id }), workspaces[index].shelfVisible != visible else { return }
        workspaces[index].shelfVisible = visible; workspaces[index].modifiedAt = Date(); changed()
    }

    func setInspectorVisible(_ visible: Bool, for id: UUID) {
        guard isReady, !isTerminating, let index = workspaces.firstIndex(where: { $0.id == id }),
              workspaces[index].inspectorVisible != visible else { return }
        workspaces[index].inspectorVisible = visible
        workspaces[index].modifiedAt = Date()
        changed()
    }

    func setStoragePolicy(_ policy: StoragePolicy, for id: UUID) async {
        await containers[id]?.setStoragePolicy(policy)
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        workspaces[index].storagePolicy = policy; workspaces[index].modifiedAt = Date(); changed()
    }

    func saveSearch(_ value: SavedFileSearch, for id: UUID) async throws {
        guard isReady, !isTerminating, value.isValid,
              let index = workspaces.firstIndex(where: { $0.id == id }) else { throw FileSearchFailure(String(localized: "The Workspace or saved query is unavailable.")) }
        guard !workspaces[index].smartFolders.contains(where: { $0.id != value.id && $0.name.caseInsensitiveCompare(value.name) == .orderedSame }) else {
            throw FileSearchFailure(String(localized: "A Smart Folder with this name already exists in this Workspace."))
        }
        if let saved = workspaces[index].smartFolders.firstIndex(where: { $0.id == value.id }) { workspaces[index].smartFolders[saved] = value }
        else { workspaces[index].smartFolders.append(value) }
        workspaces[index].modifiedAt = Date(); changed()
        guard await flush() else { throw FileSearchFailure(String(localized: "The query is kept in memory but could not be saved. Retry Save before quitting. ") + (saveFailure ?? "")) }
    }
    func deleteSearch(_ searchID: UUID, from id: UUID) async {
        guard isReady, !isTerminating, !hasPendingInteraction,
              let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        workspaces[index].smartFolders.removeAll { $0.id == searchID }
        workspaces[index].modifiedAt = Date(); changed(); _ = await flush()
    }

    func markEvidence(_ url: URL) async throws {
        guard isReady, !isTerminating, !hasPendingInteraction, operationSession.begin() else { return }
        defer { operationSession.end() }
        let source = try await evidenceGuard.makeSource(url)
        guard evidence.source(containing: url) == nil else { return }
        evidence.replace(evidence.sources + [source]); changed()
        _ = await flush() // A failed save keeps protection enabled and exposes Retry Save.
    }

    func removeEvidence(_ id: UUID) async {
        guard isReady, !isTerminating, !hasPendingInteraction, operationSession.begin() else { return }
        defer { operationSession.end() }
        let original = evidence.sources
        evidence.replace(original.filter { $0.id != id }); changed()
        if !(await flush()) { evidence.replace(original); changed() }
    }

    func flush() async -> Bool {
        guard isReady else { return loadFailure == nil }
        changed(); await saveTask?.value
        return !dirty
    }

    func changed() {
        guard isReady, !isRestoring else { return }
        for index in workspaces.indices {
            // A different window can change while this container is only part
            // way through restoring four panes. Preserve its complete saved
            // record until restoration finishes; never save empty pending panes.
            guard !restoringContainers.contains(workspaces[index].id) else { continue }
            guard let container = containers[workspaces[index].id] else { continue }
            var snapshot = workspaces[index]
            container.snapshot(into: &snapshot)
            if snapshot != workspaces[index] { snapshot.modifiedAt = Date(); workspaces[index] = snapshot }
        }
        pendingArchive = WorkspaceArchive(version: 4, workspaces: workspaces, activeWorkspaceID: lastWorkspaceID,
            bookmarks: access.bookmarks, windows: windows, activeWindowID: activeWindowID, evidenceSources: evidence.sources)
        dirty = true
        guard saveTask == nil else { return }
        saveTask = Task { [weak self] in await self?.drainSaves() }
    }

    private func drainSaves() async {
        while let archive = pendingArchive {
            pendingArchive = nil
            do { try await store.save(archive); saveFailure = nil }
            catch { saveFailure = error.localizedDescription; saveTask = nil; return }
        }
        dirty = false; saveTask = nil
    }
}

@MainActor
private final class WeakWorkspaceWindow {
    weak var value: WorkspaceViewModel?
    init(_ value: WorkspaceViewModel) { self.value = value }
}
