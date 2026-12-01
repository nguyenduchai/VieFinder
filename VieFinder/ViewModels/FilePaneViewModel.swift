import Foundation
import Observation

/// The folder view shown in a pane: browser, file operations and view mode.
@MainActor
@Observable
final class FilePaneTabViewModel: Identifiable {
    let id: UUID
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    var didChange: (@MainActor () -> Void)?
    var viewMode: BrowserViewMode = .list { didSet { if oldValue != viewMode { didChange?() } } }
    var title: String { browser.savedState.url.map { $0.lastPathComponent.isEmpty ? $0.path : $0.lastPathComponent } ?? String(localized: "Empty Pane") }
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

/// One pane of a Workspace window: a single folder view with its own history.
@MainActor
@Observable
final class FilePaneViewModel: Identifiable {
    let id: UUID
    let number: Int
    let activeTab: FilePaneTabViewModel
    var didChange: (@MainActor () -> Void)?
    private(set) var focusRequest = 0
    var tabs: [FilePaneTabViewModel] { [activeTab] }
    var activeTabID: UUID { activeTab.id }
    var browser: FileBrowserViewModel { activeTab.browser }
    var operations: FileOperationsViewModel { activeTab.operations }
    var savedState: SavedPane {
        var state = browser.savedState
        state.id = id; state.tabs = [activeTab.savedState]; state.activeTabID = activeTab.id
        return state
    }

    init(id: UUID = UUID(), number: Int, browser: FileBrowserViewModel, operations: FileOperationsViewModel,
         tabID: UUID = UUID()) {
        self.id = id
        self.number = number
        activeTab = FilePaneTabViewModel(id: tabID, browser: browser, operations: operations)
    }

    func restore(_ saved: SavedPane) async {
        guard let value = saved.tabs.first(where: { $0.id == saved.activeTabID }) ?? saved.tabs.first else {
            browser.showHiddenFiles = false; await browser.restore(saved); return
        }
        activeTab.viewMode = value.viewMode
        browser.showHiddenFiles = value.showHiddenFiles ?? false
        await browser.restore(value.browserState)
    }
    func requestFocus() { focusRequest += 1 }
}
