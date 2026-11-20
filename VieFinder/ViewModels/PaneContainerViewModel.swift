import AppKit
import Observation

/// Owns four independent panes; WorkspaceViewModel persists their value snapshots.
@MainActor
@Observable
final class PaneContainerViewModel {
    let panes: [FilePaneViewModel]
    private let session: FileOperationSession
    private let allowsPresentationChanges: @MainActor () -> Bool
    private let policyService: StoragePolicyService?
    var didChange: (@MainActor () -> Void)?
    var didFinishOperations: (@MainActor ([FileOperation]) async -> Void)?
    var splitSizes = PaneSplitSizes() { didSet { if oldValue != splitSizes { didChange?() } } }
    private(set) var layout: PaneLayout = .onePane
    private(set) var activePaneID: UUID
    private(set) var zoomedPaneID: UUID?
    var didCreateTab: (@MainActor (FilePaneTabViewModel) -> Void)?
    var allTabs: [FilePaneTabViewModel] { panes.flatMap(\.tabs) }

    var visiblePanes: ArraySlice<FilePaneViewModel> { panes.prefix(layout.paneCount) }
    var activePane: FilePaneViewModel { panes.first { $0.id == activePaneID } ?? panes[0] }
    var isBusy: Bool { session.isBusy }
    var canChangeLayout: Bool {
        !session.isBusy && !allTabs.contains {
            $0.browser.isRequestingDownload || $0.browser.isChoosingFolder || $0.operations.navigationLocked ||
            $0.operations.conflict != nil || $0.operations.showTrashConfirmation
        }
    }

    init(files: @escaping @MainActor () -> any FileSystemProviding = { FileSystemService() },
         access: any FolderAccessProviding = FolderAccessService(),
         opener: any FileOpening = FileOpeningService(),
         operations: any FileOperationsProviding = FileOperationsService(),
         clipboard: FileClipboardService = FileClipboardService(),
         workspace: Workspace? = nil, session: FileOperationSession = FileOperationSession(), transfers: TransferManager? = nil,
         settings: SettingsService? = nil,
         evidence: EvidenceProtection = EvidenceProtection(), evidenceGuard: EvidenceAccessGuard? = nil,
         nativeWindow: @escaping @MainActor () -> NSWindow? = { nil },
         unavailableVolume: @escaping @MainActor (URL) -> URL? = { _ in nil },
         allowsOperations: @escaping @MainActor () -> Bool = { true }) {
        self.session = session
        self.allowsPresentationChanges = allowsOperations
        let policyService = workspace.map { workspace in
            let classifier = StorageLocationClassifier(homeDirectory: access.homeDirectory)
            return StoragePolicyService(service: operations, policy: workspace.storagePolicy, classify: classifier.location)
        }
        self.policyService = policyService
        let operationService: any FileOperationsProviding = policyService ?? operations
        var factories: [@MainActor (UUID) -> FilePaneTabViewModel] = []
        panes = (1...4).map { number in
            let owner = PaneTabOwner()
            let make: @MainActor (UUID) -> FilePaneTabViewModel = { id in
                let permitted = { @MainActor in allowsOperations() && owner.pane?.activeTabID == id }
                let browser = FileBrowserViewModel(files: files(), access: access, opener: opener, evidence: evidence, evidenceGuard: evidenceGuard,
                    unavailableVolume: unavailableVolume, allowsFolderChoosing: { !session.isBusy && permitted() })
                browser.showHiddenFiles = settings?.defaultShowHiddenFiles ?? false
                let model = FileOperationsViewModel(browser: browser, service: operationService, access: access,
                    clipboard: clipboard, session: session, transfers: transfers, evidence: evidence, evidenceGuard: evidenceGuard,
                    policyService: policyService, nativeWindow: nativeWindow, unavailableVolume: unavailableVolume, allowsOperations: permitted,
                    copyVerification: { settings?.verifyRegularCopies == true ? settings?.defaultHashAlgorithm : nil })
                let tab = FilePaneTabViewModel(id: id, browser: browser, operations: model)
                tab.viewMode = settings?.defaultViewMode ?? .list
                return tab
            }
            factories.append(make)
            let tab = make(UUID())
            let pane = FilePaneViewModel(id: workspace?.panes[number - 1].id ?? UUID(), number: number,
                                        browser: tab.browser, operations: tab.operations, tabID: tab.id)
            pane.activeTab.viewMode = tab.viewMode
            owner.pane = pane
            return pane
        }
        layout = workspace?.layout ?? .onePane
        splitSizes = workspace?.splitSizes ?? PaneSplitSizes()
        activePaneID = panes[workspace?.activePaneIndex ?? 0].id
        for (pane, factory) in zip(panes, factories) {
            let configure: @MainActor (FilePaneTabViewModel) -> Void = { [weak self, weak pane] tab in
                guard let self, let pane else { return }
                self.configure(tab, in: pane, workspaceName: workspace?.name)
            }
            pane.tabFactory = { id in let tab = factory(id); configure(tab); return tab }
            pane.didChange = { [weak self] in self?.didChange?() }
            configure(pane.activeTab)
        }
    }

    private func configure(_ tab: FilePaneTabViewModel, in pane: FilePaneViewModel, workspaceName: String?) {
            tab.operations.transferOrigin = (workspaceName.map { $0 + " · " } ?? "") + String(localized: "Pane \(pane.number)")
            tab.operations.transferContextAvailable = { [weak self, weak pane, weak tab] in
                guard let self, let pane else { return false }
                return visiblePanes.contains { $0.id == pane.id } && pane.activeTabID == tab?.id
            }
            tab.didChange = { [weak self] in self?.didChange?() }
            tab.browser.didChange = { [weak self] in self?.didChange?() }
            tab.operations.willPresentConflict = { [weak self, weak pane] in
                guard let self, let pane else { return }
                activate(pane)
            }
            tab.operations.didFinish = { [weak self, weak pane] operations in
                guard let self, let pane else { return }
                await refreshOtherPanes(after: operations, owner: pane.id)
                await didFinishOperations?(operations)
            }
            didCreateTab?(tab)
    }

    func setLayout(_ value: PaneLayout) {
        guard canChangeLayout, value != layout else { return }
        layout = value
        zoomedPaneID = nil
        if !visiblePanes.contains(where: { $0.id == activePaneID }) { activePaneID = panes[0].id }
        activePane.requestFocus()
        didChange?()
    }

    func activate(_ pane: FilePaneViewModel, focus: Bool = false) {
        guard visiblePanes.contains(where: { $0.id == pane.id }) else { return }
        // A native sheet belongs to its originating pane. Never route commands away from it.
        if activePaneID != pane.id, allTabs.contains(where: {
            $0.browser.isRequestingDownload || $0.browser.isChoosingFolder || $0.operations.isChoosingDestination ||
            $0.operations.namePrompt != nil || $0.operations.conflict != nil || $0.operations.showTrashConfirmation
        }) { return }
        let changed = activePaneID != pane.id
        activePaneID = pane.id
        if zoomedPaneID != nil { zoomedPaneID = pane.id }
        if focus { pane.requestFocus() }
        if changed { didChange?() }
    }

    func addTab(in pane: FilePaneViewModel? = nil) {
        guard canChangeLayout, allowsPresentationChanges() else { return }
        let pane = pane ?? activePane
        guard visiblePanes.contains(where: { $0.id == pane.id }) else { return }
        activate(pane); pane.addTab()
    }
    func selectTab(_ id: UUID, in pane: FilePaneViewModel) async {
        guard canChangeLayout, allowsPresentationChanges() else { return }
        guard visiblePanes.contains(where: { $0.id == pane.id }) else { return }
        activate(pane); await pane.selectTab(id)
    }
    func closeTab(_ id: UUID, in pane: FilePaneViewModel) async {
        guard canChangeLayout, allowsPresentationChanges() else { return }
        guard visiblePanes.contains(where: { $0.id == pane.id }) else { return }
        activate(pane); await pane.closeTab(id)
    }
    func toggleZoom() {
        guard canChangeLayout, allowsPresentationChanges(), layout != .onePane else { return }
        zoomedPaneID = zoomedPaneID == nil ? activePaneID : nil
        activePane.requestFocus()
    }

    func setStoragePolicy(_ policy: StoragePolicy) async { await policyService?.setPolicy(policy) }

    func documentOutputAuthorizer(evidenceGuard: EvidenceAccessGuard) -> DocumentWriteAuthorization {
        let policy = policyService
        return { url in
            try await policy?.checkWrite(url)
            try await evidenceGuard.checkWrite(url)
        }
    }

    func batchRenameService(evidenceGuard: EvidenceAccessGuard) -> BatchRenameService {
        let policy = policyService
        return BatchRenameService { operation, destination in
            try await policy?.checkWrite(destination)
            try await evidenceGuard.authorize(operation, destination: destination)
        }
    }

    func snapshot(into workspace: inout Workspace) {
        workspace.layout = layout
        workspace.splitSizes = splitSizes
        workspace.activePaneIndex = panes.firstIndex { $0.id == activePaneID } ?? 0
        workspace.panes = panes.map(\.savedState)
    }

    func cyclePane(backwards: Bool = false) {
        let visible = Array(visiblePanes)
        let index = visible.firstIndex { $0.id == activePaneID } ?? 0
        activate(visible[(index + (backwards ? visible.count - 1 : 1)) % visible.count], focus: true)
    }

    func refreshOtherPanes(after operations: [FileOperation], owner: UUID? = nil) async {
        var changed: Set<String> = []
        var changedRoots: [URL] = []
        for operation in operations {
            switch operation {
            case let .copy(source, destination):
                changed.insert(destination.standardizedFileURL.path)
                changedRoots.append(destination.appendingPathComponent(source.lastPathComponent).standardizedFileURL)
            case let .move(source, destination):
                changed.insert(source.deletingLastPathComponent().standardizedFileURL.path)
                changed.insert(destination.standardizedFileURL.path)
                changedRoots.append(destination.appendingPathComponent(source.lastPathComponent).standardizedFileURL)
            case let .rename(source, name):
                changed.insert(source.deletingLastPathComponent().standardizedFileURL.path)
                changedRoots.append(source.deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL)
            case let .duplicate(source), let .trash(source):
                changed.insert(source.deletingLastPathComponent().standardizedFileURL.path)
            case let .newFolder(directory, name):
                changed.insert(directory.standardizedFileURL.path)
                changedRoots.append(directory.appendingPathComponent(name).standardizedFileURL)
            }
            if operation.removesSource, let source = operation.source { changedRoots.append(source.standardizedFileURL) }
        }
        for pane in panes {
          for tab in pane.tabs where pane.id != owner || tab.id != pane.activeTabID {
            let browser = tab.browser
            let affected = browser.currentURL.map { current in
                changed.contains(current.path) || changedRoots.contains { source in
                    current.path == source.path || current.path.hasPrefix(source.path + "/")
                }
            } ?? false
            // A pending navigation can target a changed directory before currentURL commits.
            if affected || browser.isLoading { await browser.refreshFromOtherPane() }
          }
        }
    }
}

@MainActor
private final class PaneTabOwner { weak var pane: FilePaneViewModel? }
