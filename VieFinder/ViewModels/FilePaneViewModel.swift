import Foundation
import Observation

@MainActor
@Observable
final class FilePaneTabViewModel: Identifiable {
    let id: UUID
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    var didChange: (@MainActor () -> Void)?
    var viewMode: BrowserViewMode = .list { didSet { if oldValue != viewMode { didChange?() } } }
    var needsLoad = false
    var title: String { browser.savedState.url.map { $0.lastPathComponent.isEmpty ? $0.path : $0.lastPathComponent } ?? String(localized: "New Tab") }
    var savedState: SavedBrowserTab {
        let state = browser.savedState
        return SavedBrowserTab(id: id, url: state.url, backHistory: state.backHistory, forwardHistory: state.forwardHistory, viewMode: viewMode, showHiddenFiles: browser.showHiddenFiles)
    }
    var hasPendingInteraction: Bool {
        browser.isLoading || browser.isChoosingFolder || browser.isRequestingDownload || operations.navigationLocked ||
        operations.conflict != nil || operations.showTrashConfirmation
    }
    init(id: UUID = UUID(), browser: FileBrowserViewModel, operations: FileOperationsViewModel) {
        self.id = id; self.browser = browser; self.operations = operations
    }
}

@MainActor
@Observable
final class FilePaneViewModel: Identifiable {
    let id: UUID
    let number: Int
    private(set) var tabs: [FilePaneTabViewModel]
    private(set) var activeTabID: UUID
    var tabFactory: (@MainActor (UUID) -> FilePaneTabViewModel)?
    var didChange: (@MainActor () -> Void)?
    private(set) var focusRequest = 0
    var activeTab: FilePaneTabViewModel { tabs.first { $0.id == activeTabID } ?? tabs[0] }
    var browser: FileBrowserViewModel { activeTab.browser }
    var operations: FileOperationsViewModel { activeTab.operations }
    var canChangeTabs: Bool { !tabs.contains(where: \.hasPendingInteraction) }
    var savedState: SavedPane {
        var state = browser.savedState
        state.id = id; state.tabs = tabs.map(\.savedState); state.activeTabID = activeTabID
        return state
    }

    init(id: UUID = UUID(), number: Int, browser: FileBrowserViewModel, operations: FileOperationsViewModel,
         tabID: UUID = UUID()) {
        self.id = id
        self.number = number
        tabs = [FilePaneTabViewModel(id: tabID, browser: browser, operations: operations)]; activeTabID = tabID
    }

    func addTab() {
        guard canChangeTabs, tabs.count < 16, let make = tabFactory else { return }
        let tab = make(UUID()); tabs.append(tab); activeTabID = tab.id
        requestFocus(); didChange?()
    }
    func closeTab(_ id: UUID) async {
        guard canChangeTabs, tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if activeTabID == id {
            await selectTab(tabs[min(index, tabs.count - 1)].id)
        }
        requestFocus(); didChange?()
    }
    func selectTab(_ id: UUID) async {
        guard canChangeTabs, let tab = tabs.first(where: { $0.id == id }) else { return }
        activeTabID = id
        if tab.needsLoad {
            tab.needsLoad = false
            await tab.browser.restore(tab.browser.savedState)
        }
        requestFocus(); didChange?()
    }
    func restore(_ saved: SavedPane) async {
        guard !saved.tabs.isEmpty, let make = tabFactory else { browser.showHiddenFiles = false; await browser.restore(saved); return }
        tabs = saved.tabs.map { value in
            let tab = make(value.id); tab.viewMode = value.viewMode; tab.browser.showHiddenFiles = value.showHiddenFiles ?? false; return tab
        }
        activeTabID = saved.activeTabID ?? tabs[0].id
        for (tab, value) in zip(tabs, saved.tabs) {
            tab.needsLoad = tab.id != activeTabID && value.url != nil
            await tab.browser.restore(value.browserState, loadContents: tab.id == activeTabID)
        }
    }
    func requestFocus() { focusRequest += 1 }
}
