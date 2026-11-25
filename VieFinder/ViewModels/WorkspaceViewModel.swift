import AppKit
import Observation
import UniformTypeIdentifiers

struct WorkspaceNamePrompt: Identifiable {
    let id = UUID()
    var workspaceID: UUID?
    var name: String
}

/// Presentation and dialogs for one window. The library owns catalog and saves.
@MainActor
@Observable
final class WorkspaceViewModel {
    let library: WorkspaceLibrary
    private(set) var id: UUID
    private(set) var activeWorkspaceID: UUID
    private(set) var panes: PaneContainerViewModel
    private(set) var isRestoring = false
    var isClosed = false
    weak var nativeWindow: NSWindow?
    var sidebarVisible: Bool {
        didSet { if oldValue != sidebarVisible { library.updateSidebar(sidebarVisible, for: id) } }
    }
    let inspector = InspectorViewModel()
    let shelf = FileShelfViewModel()
    var drawer: WorkspaceDrawer = .shelf { didSet { drawerExpandedOverride = nil } }
    /// The lower drawer collapses to a header strip while its panel has nothing to show.
    /// An explicit expand/collapse wins until the panel changes; it is not persisted.
    var drawerExpandedOverride: Bool?
    var drawerHasContent: Bool {
        switch drawer {
        case .shelf: !shelf.entries.isEmpty || shelf.failure != nil
        case .transfers: !library.transfers.tasks.isEmpty
        case .activity: !library.activity.entries(for: activeWorkspaceID).isEmpty
        }
    }
    var drawerExpanded: Bool { drawerExpandedOverride ?? drawerHasContent }
    var shelfReview: FileShelfReview?
    private var pendingShelfReview: FileShelfReview?
    var commandPaletteVisible = false
    private(set) var paletteCommands: [WorkspaceCommand] = []
    private(set) var paletteLocations: [QuickOpenLocation] = []
    private var pendingCommand: WorkspaceCommand?
    private var pendingLocation: QuickOpenLocation.Target?
    var goToFolderVisible = false
    private(set) var folderSuggestions: [FolderSuggestion] = []
    private var pendingGoTo: GoToFolderChoice?
    var searchMode: WorkspaceSearchMode = .filenames
    var embeddedSearch = false
    var indexedSearch: OCRViewModel?
    var shelfVisible: Bool {
        get { activeWorkspace.shelfVisible }
        set {
            library.setShelfVisible(newValue, for: activeWorkspaceID)
            if !newValue, drawer == .shelf { drawer = transferQueueVisible ? .transfers : activityVisible ? .activity : .shelf }
            if newValue, drawer == .shelf { drawerExpandedOverride = true }
        }
    }
    var drawerVisible: Bool { shelfVisible || transferQueueVisible || activityVisible }
    /// Activity tab in the lower drawer; session-only.
    var activityVisible = false {
        didSet {
            guard oldValue != activityVisible else { return }
            if activityVisible { drawer = .activity }
            else if drawer == .activity { drawer = shelfVisible || !transferQueueVisible ? .shelf : .transfers }
        }
    }
    var showActivityLog: (@MainActor () -> Void)?
    /// The Undo/Redo review sheet.
    var undoSheet: ActivityUndoSheet?
    var undoTarget: ActivityEntry? { library.activity.undoTarget(for: activeWorkspaceID) }
    var redoTarget: ActivityEntry? { library.activity.redoTarget(for: activeWorkspaceID) }
    var canReviewUndo: Bool { canManage && !library.hasPendingInteraction && !hasPendingFileDialog && panes.activePane.operations.isAvailable }
    var minimumContentSize: CGSize {
        let width = embeddedSearch ? 1280 : (panes.layout == .verticalSplit || panes.layout == .quad ? 1000 : 800) + (inspectorVisible ? 280 : 0)
        let height = embeddedSearch ? 620 : (panes.layout == .horizontalSplit || panes.layout == .quad ? 600 : 420)
        return CGSize(width: width, height: height + (drawerVisible ? (drawerExpanded ? 260 : 36) : 0))
    }
    var inspectorVisible: Bool {
        get { activeWorkspace.inspectorVisible }
        set { library.setInspectorVisible(newValue, for: activeWorkspaceID) }
    }
    var transferQueueVisible: Bool {
        get { activeWorkspace.transferQueueVisible }
        set {
            library.setTransferQueueVisible(newValue, for: activeWorkspaceID)
            if !newValue, drawer == .transfers { drawer = shelfVisible ? .shelf : activityVisible ? .activity : .transfers }
            if newValue, drawer == .transfers { drawerExpandedOverride = true }
        }
    }
    var previewItems: [FileItem] {
        let browser = panes.activePane.browser
        return browser.items.filter { browser.selection.contains($0.id) }
    }
    var canPreview: Bool {
        allowsInteraction && !hasPendingFileDialog && !panes.isBusy && !panes.activePane.browser.isLoading &&
        !panes.activePane.browser.isRequestingDownload && !previewItems.isEmpty
    }
    var comparison: FolderCompareViewModel?
    var duplicateFinder: DuplicateFinderViewModel?
    var batchRename: BatchRenameViewModel?
    var fileSearch: FileSearchViewModel?
    var searchRemoval: SavedFileSearch?
    var documentTools: DocumentToolsViewModel?
    var ocr: OCRViewModel?
    var ocrDeletionFailure: String?
    var quickLookAction: (() -> Void)?
    var namePrompt: WorkspaceNamePrompt?
    var deletionCandidate: Workspace?
    var evidenceRemoval: EvidenceSource?

    var workspaces: [Workspace] { library.workspaces }
    var isReady: Bool { library.isReady }
    var loadFailure: String? { library.loadFailure }
    var saveFailure: String? { library.saveFailure }
    var accessIssue: String? { library.accessIssue }
    var isTerminating: Bool {
        get { library.isTerminating }
        set { library.isTerminating = newValue }
    }
    var activeWorkspace: Workspace { workspaces.first { $0.id == activeWorkspaceID } ?? workspaces[0] }
    var canManage: Bool { canModify && namePrompt == nil && deletionCandidate == nil && evidenceRemoval == nil }
    var allowsInteraction: Bool { isReady && !isRestoring && !isTerminating && !isClosed && namePrompt == nil && deletionCandidate == nil && evidenceRemoval == nil }
    var hasPendingFileDialog: Bool {
        undoSheet != nil || commandPaletteVisible || shelfReview != nil || shelf.isBusy || indexedSearch != nil || comparison != nil || duplicateFinder != nil || batchRename != nil || fileSearch != nil || searchRemoval != nil || ocr != nil || documentTools != nil || panes.allTabs.contains {
            $0.browser.isChoosingFolder || $0.operations.isChoosingDestination || $0.operations.namePrompt != nil
                || $0.operations.showTrashConfirmation || $0.operations.conflict != nil
        }
    }
    var canClose: Bool {
        canCloseIgnoringWorkspaceDialogs && undoSheet == nil && !commandPaletteVisible && shelfReview == nil && !shelf.isBusy && indexedSearch == nil && namePrompt == nil && deletionCandidate == nil && evidenceRemoval == nil && comparison == nil && duplicateFinder == nil && batchRename == nil && fileSearch == nil && searchRemoval == nil && ocr == nil && documentTools == nil
    }
    private var canModify: Bool { isReady && !isTerminating && !isClosed && undoSheet == nil && !commandPaletteVisible && shelfReview == nil && !shelf.isBusy && indexedSearch == nil && comparison == nil && duplicateFinder == nil && batchRename == nil && fileSearch == nil && searchRemoval == nil && ocr == nil && documentTools == nil && canCloseIgnoringWorkspaceDialogs }
    private var canCloseIgnoringWorkspaceDialogs: Bool {
        !isRestoring && !panes.isBusy && panes.canChangeLayout && !panes.allTabs.contains { ($0.browser.isLoading || $0.browser.isRequestingDownload) }
    }

    init(library: WorkspaceLibrary, window: SavedWindow) {
        self.library = library; id = window.id; activeWorkspaceID = window.workspaceID
        sidebarVisible = window.sidebarVisible
        panes = library.placeholder()
        library.register(self)
    }

    /// Retains initializer injection for the existing single-window unit fixtures.
    convenience init(store: any WorkspaceStoring = WorkspaceStore(url: WorkspaceStore.defaultURL),
         access: any WorkspaceAccessProviding = FolderAccessService(),
         files: @escaping @MainActor () -> any FileSystemProviding = { FileSystemService() },
         operations: (any FileOperationsProviding)? = nil,
         opener: any FileOpening = FileOpeningService(), clipboard: FileClipboardService = FileClipboardService()) {
        let library = WorkspaceLibrary(store: store, access: access, files: files, operations: operations, opener: opener, clipboard: clipboard)
        self.init(library: library, window: library.windows[0])
    }

    func openComparison() {
        guard canManage, !library.hasPendingInteraction else { return }
        let access = WindowFolderAccess(access: library.access) { [weak self] in
            guard let window = self?.nativeWindow else { return nil }
            return window.attachedSheet ?? window
        }
        comparison = FolderCompareViewModel(access: access, initialFolder: panes.activePane.browser.currentURL,
            unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) })
    }
    func closeComparison() { comparison?.cancel(); comparison = nil }

    func openDuplicateFinder() {
        guard canManage, !library.hasPendingInteraction else { return }
        let access = WindowFolderAccess(access: library.access) { [weak self] in
            guard let window = self?.nativeWindow else { return nil }
            return window.attachedSheet ?? window
        }
        duplicateFinder = DuplicateFinderViewModel(access: access, initialFolder: panes.activePane.browser.currentURL,
            unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) })
    }
    func closeDuplicateFinder() { duplicateFinder?.cancel(); duplicateFinder = nil }

    var canBatchRename: Bool {
        canManage && !library.hasPendingInteraction && panes.activePane.operations.canRemoveSelection &&
        panes.activePane.browser.currentURL != nil && !panes.activePane.browser.isLoading
    }
    func openBatchRename() {
        guard canBatchRename else { return }
        let container = panes, browser = panes.activePane.browser
        let items = browser.items.filter { browser.selection.contains($0.id) }
        batchRename = BatchRenameViewModel(items: items, service: container.batchRenameService(evidenceGuard: library.evidenceGuard),
            session: library.operationSession,
            unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) },
            didFinish: { operations in
                await container.refreshOtherPanes(after: operations)
                await container.didFinishOperations?(operations)
            })
        batchRename?.activity = library.activity
        batchRename?.activityWorkspaceID = activeWorkspaceID
    }
    /// Checks every item of an entry (off the main thread) and shows the review sheet.
    func reviewUndo(_ entry: ActivityEntry? = nil, redo: Bool = false) async {
        guard canReviewUndo, let entry = entry ?? (redo ? redoTarget : undoTarget),
              entry.workspaceID == activeWorkspaceID, library.activity.canUndo(entry) else { return }
        let check = library.evidence.protectionCheck
        undoSheet = ActivityUndoSheet(plan: nil, entry: entry)
        let plan = await Task.detached(priority: .userInitiated) { ActivityUndoPlanner.plan(entry, isProtected: check) }.value
        guard undoSheet?.entry.id == entry.id, undoSheet?.plan == nil else { return }
        undoSheet?.plan = plan
    }

    func confirmUndo() async {
        guard var sheet = undoSheet, let plan = sheet.plan, sheet.result == nil, !sheet.isRunning, !plan.runnable.isEmpty else { return }
        sheet.isRunning = true; undoSheet = sheet
        // The sheet blocks other work; performUndo applies its own admission checks.
        let outcome = await panes.activePane.operations.performUndo(plan)
        guard let outcome else { undoSheet?.isRunning = false; return }
        let entry = library.activity.recordReversal(of: plan.entry, items: outcome.items, blocked: outcome.blocked, failure: outcome.failure)
        undoSheet?.isRunning = false
        undoSheet?.result = entry
    }

    func closeUndoSheet() {
        guard undoSheet?.isRunning != true else { return }
        undoSheet = nil
    }

    func closeBatchRename() {
        guard batchRename?.isBusy != true else { return }
        batchRename = nil
    }

    var canOpenSearch: Bool { canManage && !library.hasPendingInteraction }
    func openSearch(_ saved: SavedFileSearch? = nil, embedded: Bool = false) {
        guard canOpenSearch else { return }
        let workspaceID = activeWorkspaceID, origin = panes.activePane
        embeddedSearch = embedded; searchMode = .filenames
        var relocated = saved
        if let root = saved?.definition.folderURL { relocated?.definition.folderURL = library.access.restoredURL(for: root) }
        fileSearch = FileSearchViewModel(workspaceRoots: panes.allTabs.compactMap { $0.browser.savedState.url },
            currentFolder: origin.browser.savedState.url, saved: relocated,
            unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) },
            save: { [weak self] value in
                guard let self, !isClosed, activeWorkspaceID == workspaceID, fileSearch != nil, !library.operationSession.isBusy else { throw FileSearchFailure(String(localized: "The originating Workspace is no longer available.")) }
                try await library.saveSearch(value, for: workspaceID)
            },
            reveal: { [weak self] hit in
                guard let self, !isClosed, activeWorkspaceID == workspaceID, fileSearch != nil else { throw FileSearchFailure(String(localized: "The originating pane is no longer available.")) }
                let parent = hit.url.deletingLastPathComponent().standardizedFileURL
                await origin.browser.navigate(to: parent)
                try Task.checkCancellation()
                guard origin.browser.currentURL == parent, origin.browser.failure == nil else { throw FileSearchFailure(String(localized: "Unable to open the result's enclosing folder. Check its access and availability.")) }
                origin.browser.selection = origin.browser.items.contains(where: { $0.id == hit.url }) ? [hit.url] : []
                fileSearch = nil; indexedSearch = nil; embeddedSearch = false; panes.activate(origin, focus: true)
            })
    }
    func closeSearch() {
        guard fileSearch?.isSaving != true, indexedSearch?.isBusy != true else { return }
        indexedSearch?.cancelAll(); indexedSearch = nil
        fileSearch?.cancel(); fileSearch = nil; embeddedSearch = false
    }

    func openCentralSearch() {
        guard canOpenSearch else { return }
        openSearch(embedded: true)
        if embeddedSearch { selectSearchMode(library.settings.defaultSearchMode) }
    }

    func selectSearchMode(_ mode: WorkspaceSearchMode) {
        guard embeddedSearch, fileSearch?.canEdit == true, indexedSearch?.isBusy != true else { return }
        searchMode = mode
        guard mode == .indexedText, indexedSearch == nil else { return }
        let workspaceID = activeWorkspaceID, origin = panes.activePane, tabID = origin.activeTabID
        indexedSearch = OCRViewModel(workspaceID: workspaceID, inputs: [], index: library.ocrIndex,
            unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) },
            reveal: { [weak self] source in
                guard let self, !isClosed, activeWorkspaceID == workspaceID, origin.activeTabID == tabID, embeddedSearch else {
                    throw OCRFailure(String(localized: "The originating search pane is no longer available."))
                }
                await origin.browser.navigate(to: source.url.deletingLastPathComponent())
                try Task.checkCancellation()
                guard origin.browser.failure == nil, origin.browser.currentURL?.standardizedFileURL == source.url.deletingLastPathComponent().standardizedFileURL else {
                    throw OCRFailure(String(localized: "Unable to reveal this indexed source. Check access and availability."))
                }
                origin.browser.selection = origin.browser.items.contains { $0.id == source.url } ? [source.url] : []
                indexedSearch = nil; fileSearch?.cancel(); fileSearch = nil; embeddedSearch = false
                panes.activate(origin, focus: true)
            })
    }

    var canCollectOnShelf: Bool { allowsInteraction && !hasPendingFileDialog && panes.activePane.operations.canTransfer && !previewItems.isEmpty }
    func collectOnShelf() async {
        guard canCollectOnShelf else { return }
        let urls = previewItems.map(\.url)
        shelfVisible = true; drawer = .shelf
        await shelf.collect(urls)
    }
    var canCopyShelf: Bool {
        allowsInteraction && !hasPendingFileDialog && !shelf.selectedEntries.isEmpty && panes.activePane.operations.canPasteTransfer
    }
    var canMoveShelf: Bool { canCopyShelf && !shelf.selectedEntries.contains { library.evidence.intersects($0.url) } }
    func reviewShelf(move: Bool) {
        guard move ? canMoveShelf : canCopyShelf, let destination = panes.activePane.browser.currentURL else { return }
        shelfReview = FileShelfReview(workspaceID: activeWorkspaceID, paneID: panes.activePaneID, tabID: panes.activePane.activeTabID,
            entries: shelf.selectedEntries, destination: destination, move: move)
    }
    func confirmShelf(_ review: FileShelfReview) {
        guard shelfReview?.id == review.id else { return }
        pendingShelfReview = review
        shelfReview = nil
    }
    /// Start after dismissal so a conflict sheet can attach to the browser window.
    func performPendingShelf() async {
        guard let review = pendingShelfReview else { return }
        pendingShelfReview = nil
        guard canManage, !library.hasPendingInteraction, review.workspaceID == activeWorkspaceID,
              let pane = panes.visiblePanes.first(where: { $0.id == review.paneID }), pane.activeTabID == review.tabID else { return }
        await pane.operations.transferShelf(review.entries, to: review.destination, move: review.move)
    }

    func revealShelf(_ entry: FileShelfEntry) async {
        guard canManage, !library.hasPendingInteraction else { return }
        let origin = panes.activePane
        await origin.browser.navigate(to: entry.url.deletingLastPathComponent())
        if origin.browser.items.contains(where: { $0.id == entry.url }) { origin.browser.selection = [entry.url] }
    }

    func showCommandPalette() {
        guard canManage, !library.hasPendingInteraction else { return }
        let browser = panes.activePane.browser, operations = panes.activePane.operations
        paletteCommands = WorkspaceCommand.allCases.filter { command in
            switch command {
            case .back: browser.canGoBack
            case .forward: browser.canGoForward
            case .up: browser.canGoUp
            case .refresh: browser.currentURL != nil
            case .closeTab: panes.activePane.tabs.count > 1
            case .newTab: panes.activePane.tabs.count < 16
            case .zoom: panes.layout != .onePane
            case .collect: canCollectOnShelf
            case .copyShelf: canCopyShelf
            case .moveShelf: canMoveShelf
            case .batchRename: canBatchRename
            case .openFolder: browser.canChooseFolder && !operations.navigationLocked
            default: true
            }
        }
        paletteLocations = quickOpenLocations()
        pendingCommand = nil; pendingLocation = nil; commandPaletteVisible = true
    }
    func chooseLocation(_ location: QuickOpenLocation) {
        guard commandPaletteVisible, paletteLocations.contains(location) else { return }
        pendingLocation = location.target; commandPaletteVisible = false
    }
    func chooseCommand(_ command: WorkspaceCommand) {
        guard commandPaletteVisible, paletteCommands.contains(command) else { return }
        pendingCommand = command; commandPaletteVisible = false
    }
    /// SwiftUI calls this after the native palette sheet has actually dismissed.
    func performPendingCommand() {
        if let target = pendingLocation {
            pendingLocation = nil
            guard canManage, !library.hasPendingInteraction else { return }
            openQuickOpenTarget(target)
            return
        }
        guard let command = pendingCommand else { return }; pendingCommand = nil
        guard canManage, !library.hasPendingInteraction else { return }
        let pane = panes.activePane, browser = pane.browser
        switch command {
        case .openFolder: Task { await browser.chooseFolder() }
        case .back: Task { await browser.goBack() }
        case .forward: Task { await browser.goForward() }
        case .up: Task { await browser.goUp() }
        case .refresh: Task { await browser.refresh() }
        case .newTab: panes.addTab()
        case .closeTab: Task { await panes.closeTab(pane.activeTabID, in: pane) }
        case .zoom: panes.toggleZoom()
        case .onePane: panes.setLayout(.onePane)
        case .sideBySide: panes.setLayout(.verticalSplit)
        case .stacked: panes.setLayout(.horizontalSplit)
        case .quad: panes.setLayout(.quad)
        case .inspector: inspectorVisible.toggle()
        case .shelf: shelfVisible = true; drawer = .shelf
        case .collect: Task { await collectOnShelf() }
        case .copyShelf: reviewShelf(move: false)
        case .moveShelf: reviewShelf(move: true)
        case .centralSearch: openCentralSearch()
        case .filenameSearch: openSearch()
        case .ocr: openOCR()
        case .pdf: openDocumentTools(.pdf)
        case .archives: openDocumentTools(.archive)
        case .compare: openComparison()
        case .duplicates: openDuplicateFinder()
        case .batchRename: openBatchRename()
        case .newWorkspace: promptForName(rename: false)
        case .renameWorkspace: promptForName(rename: true)
        }
    }

    // MARK: Quick Open and Go to Folder

    private func abbreviated(_ url: URL) -> String {
        guard let home = library.access.homeDirectory?.standardizedFileURL.path, url.path.hasPrefix(home + "/") || url.path == home else { return url.path }
        return "~" + url.path.dropFirst(home.count)
    }

    private func displayName(_ url: URL) -> String { url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent }

    /// Folders this window has visited, most recent first: open tabs, then their histories.
    private var knownFolders: [(url: URL, note: String)] {
        var seen = Set<URL>(), result: [(URL, String)] = []
        func add(_ url: URL?, _ note: String) {
            guard let url = url?.standardizedFileURL, seen.insert(url).inserted else { return }
            result.append((url, note))
        }
        for pane in panes.visiblePanes { add(pane.browser.currentURL, String(localized: "Pane \(pane.number)")) }
        for pane in panes.visiblePanes {
            for tab in pane.tabs {
                add(tab.browser.currentURL, String(localized: "Pane \(pane.number) tab"))
                tab.browser.backHistory.reversed().forEach { add($0, String(localized: "Recent")) }
                tab.browser.forwardHistory.reversed().forEach { add($0, String(localized: "Recent")) }
            }
        }
        return result
    }

    private func quickOpenLocations() -> [QuickOpenLocation] {
        var result: [QuickOpenLocation] = workspaces.map { workspace in
            QuickOpenLocation(target: .workspace(workspace.id), group: .workspaces, title: workspace.displayName,
                              detail: workspace.id == activeWorkspaceID ? String(localized: "Current Workspace") : workspace.storagePolicy.title,
                              symbol: "square.grid.2x2")
        }
        let open = Set(panes.visiblePanes.flatMap { $0.tabs.compactMap { $0.browser.currentURL?.standardizedFileURL } })
        for folder in knownFolders where !open.contains(folder.url) {
            result.append(QuickOpenLocation(target: .folder(folder.url), group: .recent, title: displayName(folder.url),
                                            detail: abbreviated(folder.url.deletingLastPathComponent()), symbol: "clock"))
        }
        for pane in panes.visiblePanes {
            for (index, tab) in pane.tabs.enumerated() where tab.browser.currentURL != nil {
                result.append(QuickOpenLocation(target: .tab(pane: pane.id, tab: tab.id), group: .tabs, title: tab.title,
                                                detail: pane.tabs.count > 1 ? String(localized: "Pane \(pane.number) · tab \(index + 1)") : String(localized: "Pane \(pane.number)"),
                                                symbol: "rectangle.stack"))
            }
        }
        for location in FavoriteLocation.allCases {
            result.append(QuickOpenLocation(target: .favorite(location), group: .favorites, title: location.title,
                                            detail: panes.activePane.browser.favoriteURL(location).map(abbreviated) ?? "",
                                            symbol: location.symbol))
        }
        return result
    }

    private func openQuickOpenTarget(_ target: QuickOpenLocation.Target) {
        let browser = panes.activePane.browser
        switch target {
        case .workspace(let id): Task { await select(id) }
        case .folder(let url): Task { await browser.navigate(to: url) }
        case .favorite(let location): Task { await browser.openFavorite(location) }
        case .tab(let paneID, let tabID):
            guard let pane = panes.visiblePanes.first(where: { $0.id == paneID }) else { return }
            panes.activate(pane, focus: true)
            Task { await panes.selectTab(tabID, in: pane) }
        }
    }

    var canGoToFolder: Bool {
        canManage && !library.hasPendingInteraction && !panes.activePane.operations.navigationLocked && !panes.activePane.browser.isChoosingFolder
    }

    func showGoToFolder() {
        guard canGoToFolder else { return }
        var suggestions = knownFolders.map { folder in
            FolderSuggestion(source: .folder(folder.url), title: displayName(folder.url), path: abbreviated(folder.url),
                             note: folder.note, symbol: "folder")
        }
        let known = Set(knownFolders.map(\.url))
        for location in FavoriteLocation.allCases {
            guard let url = panes.activePane.browser.favoriteURL(location)?.standardizedFileURL, !known.contains(url) else { continue }
            suggestions.append(FolderSuggestion(source: .favorite(location), title: location.title, path: abbreviated(url),
                                                note: String(localized: "Favorite"), symbol: location.symbol))
        }
        for volume in library.storage.volumes where !known.contains(volume.url.standardizedFileURL) {
            let protected = library.evidence.source(containing: volume.url) != nil
            suggestions.append(FolderSuggestion(source: .storage(volume.url), title: volume.name, path: volume.url.path,
                                                note: protected ? String(localized: "Volume · read only") : String(localized: "Volume"), symbol: "externaldrive"))
        }
        folderSuggestions = suggestions
        pendingGoTo = nil
        goToFolderVisible = true
    }

    func chooseGoTo(_ choice: GoToFolderChoice) {
        guard goToFolderVisible else { return }
        pendingGoTo = choice; goToFolderVisible = false
    }

    /// Runs after the Go to Folder sheet has dismissed, in the window's active pane.
    func performPendingGoTo() {
        guard let choice = pendingGoTo else { return }; pendingGoTo = nil
        guard canGoToFolder else { return }
        let browser = panes.activePane.browser
        switch choice {
        case .suggestion(.folder(let url)): Task { await browser.navigate(to: url) }
        case .suggestion(.favorite(let location)): Task { await browser.openFavorite(location) }
        case .suggestion(.storage(let url)): Task { await browser.openStorage(url) }
        case .typed(let text):
            browser.pathText = text
            Task { await browser.submitPath() }
        }
    }

    func openDocumentTools(_ tab: DocumentToolTab) {
        guard canManage, !library.hasPendingInteraction else { return }
        let container = panes, origin = panes.activePane, inputs = previewItems.map(\.url)
        let access = WindowFolderAccess(access: library.access) { [weak self] in
            guard let window = self?.nativeWindow else { return nil }; return window.attachedSheet ?? window
        }
        let authorize = container.documentOutputAuthorizer(evidenceGuard: library.evidenceGuard)
        documentTools = DocumentToolsViewModel(inputs: inputs, tab: tab,
            pdf: PDFToolsService(authorize: authorize), archives: ArchiveService(authorize: authorize),
            access: access, session: library.operationSession,
            picker: { [weak self] archive in
                guard let self else { return [] }
                return await DocumentPanels.files(archive: archive, startingAt: origin.browser.currentURL,
                    window: nativeWindow?.attachedSheet ?? nativeWindow)
            }, unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) },
            didWrite: { url in
                let operations: [FileOperation] = [.newFolder(url.deletingLastPathComponent(), name: url.lastPathComponent)]
                await container.refreshOtherPanes(after: operations)
                await container.didFinishOperations?(operations)
            })
    }
    func closeDocumentTools() {
        guard documentTools?.canEdit != false else { return }
        documentTools?.release(); documentTools = nil
    }

    func openOCR() {
        guard canManage, !library.hasPendingInteraction else { return }
        let workspaceID = activeWorkspaceID, origin = panes.activePane
        let inputs = previewItems.filter { item in
            !item.isDirectory && (item.url.pathExtension.caseInsensitiveCompare("pdf") == .orderedSame ||
                UTType(filenameExtension: item.url.pathExtension)?.conforms(to: .image) == true)
        }.map(\.url)
        ocr = OCRViewModel(workspaceID: workspaceID, inputs: inputs, index: library.ocrIndex,
            unavailable: { [weak self] in self?.library.storage.unavailableVolume(containing: $0) },
            reveal: { [weak self] source in
                guard let self, !isClosed, activeWorkspaceID == workspaceID, ocr != nil else { throw OCRFailure(String(localized: "The originating Workspace is no longer available.")) }
                let parent = source.url.deletingLastPathComponent().standardizedFileURL
                await origin.browser.navigate(to: parent)
                try Task.checkCancellation()
                guard origin.browser.currentURL == parent, origin.browser.failure == nil else { throw OCRFailure(String(localized: "Unable to show this source. Check its access and availability.")) }
                origin.browser.selection = origin.browser.items.contains { $0.id == source.url } ? [source.url] : []
                ocr = nil; panes.activate(origin, focus: true)
            })
    }
    func closeOCR() { guard ocr?.isBusy != true else { return }; ocr?.cancelAll(); ocr = nil }

    func start() async {
        guard !isRestoring else { return }
        isRestoring = true
        await library.start()
        if isReady {
            if !library.windows.contains(where: { $0.id == id }), let first = library.windows.first {
                id = first.id; activeWorkspaceID = first.workspaceID; library.register(self)
                sidebarVisible = first.sidebarVisible
            }
            panes = await library.container(for: activeWorkspace)
            drawer = activeWorkspace.transferQueueVisible ? .transfers : .shelf
            panes.activePane.requestFocus()
        }
        isRestoring = false; library.changed()
    }

    func select(_ id: UUID) async {
        guard canManage, id != activeWorkspaceID, workspaces.contains(where: { $0.id == id }) else { return }
        if let owner = library.owner(of: id), owner.id != self.id { library.showWindow?(owner.id); return }
        library.changed(); activeWorkspaceID = id
        library.select(id, in: self.id)
        isRestoring = true; panes = await library.container(for: activeWorkspace)
        drawer = activeWorkspace.transferQueueVisible ? .transfers : .shelf
        panes.activePane.requestFocus(); isRestoring = false
        library.changed()
    }

    func promptForName(rename: Bool) {
        guard canManage else { return }
        var name = String(localized: "Untitled Workspace"), suffix = 2
        while workspaces.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            name = String(localized: "Untitled Workspace \(suffix)"); suffix += 1
        }
        namePrompt = WorkspaceNamePrompt(workspaceID: rename ? activeWorkspaceID : nil, name: rename ? activeWorkspace.name : name)
    }

    func nameError(_ name: String, excluding id: UUID?) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard WorkspaceArchive.validName(name) else { return String(localized: "Enter a name of 1–128 characters without control characters.") }
        guard !workspaces.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            return String(localized: "A Workspace with this name already exists.")
        }
        return nil
    }

    func submitName(_ prompt: WorkspaceNamePrompt) async {
        guard canModify, nameError(prompt.name, excluding: prompt.workspaceID) == nil else { return }
        let name = prompt.name.trimmingCharacters(in: .whitespacesAndNewlines)
        namePrompt = nil
        if let id = prompt.workspaceID {
            guard library.owner(of: id).map({ $0.id == self.id }) ?? true else { return }
            library.rename(id, name: name)
        } else { await select(library.addWorkspace(name: name).id) }
    }

    func delete(_ id: UUID) async {
        guard canModify, workspaces.contains(where: { $0.id == id }),
              library.owner(of: id).map({ $0.id == self.id }) ?? true else { return }
        isRestoring = true
        defer { isRestoring = false }
        do { try await library.ocrIndex.clear(id) }
        catch { ocrDeletionFailure = String(localized: "The Workspace was kept because its local OCR index could not be removed: ") + error.localizedDescription; deletionCandidate = nil; return }
        library.changed(); library.removeWorkspace(id)
        if activeWorkspaceID == id {
            let replacement = workspaces.first { library.owner(of: $0.id) == nil } ?? library.createWorkspace()
            activeWorkspaceID = replacement.id; library.select(replacement.id, in: self.id)
            isRestoring = true; panes = await library.container(for: replacement)
            panes.activePane.requestFocus(); isRestoring = false
        }
        deletionCandidate = nil; library.changed()
    }

    func setStoragePolicy(_ policy: StoragePolicy) async {
        guard canManage, activeWorkspace.storagePolicy != policy else { return }
        isRestoring = true; await library.setStoragePolicy(policy, for: activeWorkspaceID); isRestoring = false
        library.changed()
    }

    func flush() async -> Bool { await library.flush() }
}
