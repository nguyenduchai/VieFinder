import AppKit
import SwiftUI

struct AppCommands: Commands {
    let windows: WindowCoordinator
    private var workspaces: WorkspaceViewModel { windows.commandModel }
    private var locked: Bool { windows.activeModel == nil || !workspaces.isReady || workspaces.isRestoring || workspaces.isTerminating }
    private var panes: PaneContainerViewModel { workspaces.panes }
    private var browser: FileBrowserViewModel { panes.activePane.browser }
    private var operations: FileOperationsViewModel { panes.activePane.operations }

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            // Text fields keep their own Undo; otherwise ⌘Z reviews the newest file operation.
            Button(undoTitle) {
                if !Self.sendToTextEditor(redo: false) {
                    if locked || workspaces.undoTarget == nil { NSSound.beep() } else { runWorkspace { await $0.reviewUndo() } }
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            Button(redoTitle) {
                if !Self.sendToTextEditor(redo: true) {
                    if locked || workspaces.redoTarget == nil { NSSound.beep() } else { runWorkspace { await $0.reviewUndo(redo: true) } }
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            Divider()
            Button("Activity Log…") { windows.showActivityLog() }
                .keyboardShortcut("l", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .newItem) {
            Button("New Window") { windows.newWindow() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!windows.canOpenWindow)
            Button("Show Main Window") { windows.showMainWindow() }
            .keyboardShortcut("0", modifiers: .command)
        }
        CommandGroup(after: .newItem) {
            Button("Open Folder…") { runBrowser { await $0.chooseFolder() } }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(locked || (!browser.canChooseFolder || operations.navigationLocked))
            Button("Download from iCloud") { runBrowser { await $0.downloadSelection() } }
                .disabled(locked || !browser.canDownloadSelection)
            Button("Quick Look") { workspaces.quickLookAction?() }
                .disabled(locked || !workspaces.canPreview)
            Button("Open") { runBrowser { await $0.open($0.selection) } }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(locked || (browser.selection.count != 1 || !operations.isAvailable))
        }
        CommandGroup(after: .newItem) {
            Divider()
            Button("New Folder…") { operations.promptForName(rename: false) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(locked || !operations.canWriteCurrentFolder)
            Button("Rename…") { operations.promptForName(rename: true) }
                .disabled(locked || browser.selection.count != 1 || !operations.canRemoveSelection)
            Button("Batch Rename…") { workspaces.openBatchRename() }
                .disabled(locked || !workspaces.canBatchRename)
            Button("Duplicate") { runOperations { await $0.duplicate() } }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(locked || !operations.canDuplicateSelection)
            Button("Copy To…") { runOperations { await $0.chooseDestination(move: false) } }
                .disabled(locked || (browser.selection.isEmpty || !operations.canTransfer))
            Button("Move To…") { runOperations { await $0.chooseDestination(move: true) } }
                .disabled(locked || !operations.canMoveTransfer)
            Button("Move to Trash…") { operations.confirmTrash() }
                .disabled(locked || !operations.canRemoveSelection)
            Divider()
            Button("Mark Current Folder as Evidence Source") { runOperations { await $0.markEvidenceSource(currentFolder: true) } }
                .disabled(locked || !operations.isAvailable || browser.currentURL == nil || browser.currentURL.map { workspaces.library.evidence.source(containing: $0) != nil } == true)
            Button("Copy as Evidence…") { runOperations { await $0.copyAsEvidence() } }
                .disabled(locked || !operations.canCopyAsEvidence)
            Menu("Evidence Sources") {
                if workspaces.library.evidence.sources.isEmpty { Text("No protected sources") }
                ForEach(workspaces.library.evidence.sources) { source in
                    Button(String(localized: "Remove Protection: \(source.url.path)")) { workspaces.evidenceRemoval = source }
                }
            }.disabled(locked || !workspaces.canManage)
        }
        CommandMenu("Go") {
            Button("Back") { runBrowser { await $0.goBack() } }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(locked || (!browser.canGoBack || operations.navigationLocked))
            Button("Forward") { runBrowser { await $0.goForward() } }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(locked || (!browser.canGoForward || operations.navigationLocked))
            Button("Enclosing Folder") { runBrowser { await $0.goUp() } }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(locked || (!browser.canGoUp || operations.navigationLocked))
            Button("Refresh") { runBrowser { await $0.refresh() } }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(locked || browser.currentURL == nil || browser.isLoading || operations.navigationLocked)
            Button("Go to Folder…") { workspaces.showGoToFolder() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(locked || !workspaces.canGoToFolder)
            Divider()
            Button("iCloud Drive") { runBrowser { await $0.openICloudDrive() } }
                .disabled(locked || !browser.canChooseFolder)
            ForEach(FavoriteLocation.allCases) { location in
                Button(location.title) { runBrowser { await $0.openFavorite(location) } }
                    .disabled(locked || (panes.isBusy || browser.isChoosingFolder || operations.navigationLocked))
            }
        }
        CommandMenu("Tools") {
            Button("Commands…") { workspaces.showCommandPalette() }
                .keyboardShortcut("p", modifiers: [.command, .control])
                .disabled(locked || !workspaces.canManage || workspaces.library.hasPendingInteraction)
            Button("Workspace Search") { workspaces.openCentralSearch() }
                .keyboardShortcut("f", modifiers: [.command, .control])
                .disabled(locked || !workspaces.canOpenSearch)
            Divider()
            Button("PDF Tools…") { workspaces.openDocumentTools(.pdf) }
                .disabled(locked || !workspaces.canManage || workspaces.library.hasPendingInteraction)
            Button("Archive Browser & ZIP…") { workspaces.openDocumentTools(.archive) }
                .disabled(locked || !workspaces.canManage || workspaces.library.hasPendingInteraction)
            Button("OCR & Indexed Text…") { workspaces.openOCR() }
                .disabled(locked || !workspaces.canManage || workspaces.library.hasPendingInteraction)
            Button("Search…") { workspaces.openSearch() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(locked || !workspaces.canOpenSearch)
            Button("Duplicate Finder…") { workspaces.openDuplicateFinder() }
                .disabled(locked || !workspaces.canManage || workspaces.library.hasPendingInteraction)
            Button("Compare Folders…") { workspaces.openComparison() }
                .disabled(locked || !workspaces.canManage || workspaces.library.hasPendingInteraction)
        }
        CommandMenu("Workspace") {
            Button("New Workspace…") { workspaces.promptForName(rename: false) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(locked || (!workspaces.canManage))
            Button("Rename Workspace…") { workspaces.promptForName(rename: true) }
                .disabled(locked || (!workspaces.canManage))
            Button("Delete Workspace…") { workspaces.deletionCandidate = workspaces.activeWorkspace }
                .disabled(locked || (!workspaces.canManage))
            Menu("Open Workspace in New Window") {
                ForEach(workspaces.workspaces) { workspace in
                    Button(workspace.name) { windows.openWorkspace(workspace.id) }
                }
            }.disabled(!windows.canOpenWindow)
            Divider()
            Menu("Storage Policy") {
                ForEach(StoragePolicy.allCases) { policy in
                    Toggle(policy.title, isOn: Binding(get: { workspaces.activeWorkspace.storagePolicy == policy }, set: { selected in
                        if selected { runWorkspace { await $0.setStoragePolicy(policy) } }
                    }))
                }
            }.disabled(locked || (!workspaces.canManage))
            Divider()
            ForEach(workspaces.workspaces) { workspace in
                Toggle(workspace.name, isOn: Binding(get: { workspaces.activeWorkspaceID == workspace.id }, set: { selected in
                    if selected { runWorkspace { await $0.select(workspace.id) } }
                })).disabled(locked || (!workspaces.canManage))
            }
        }
        CommandGroup(replacing: .sidebar) {
            Toggle("Show Sidebar", isOn: Binding(get: { workspaces.sidebarVisible }, set: { workspaces.sidebarVisible = $0 }))
                .keyboardShortcut("s", modifiers: [.command, .control])
                .disabled(locked)
        }
        CommandGroup(after: .sidebar) {
            Toggle("Show File Shelf", isOn: Binding(get: { workspaces.shelfVisible }, set: {
                workspaces.shelfVisible = $0; if $0 { workspaces.drawer = .shelf }
            })).disabled(locked)
            Button("Add Selection to File Shelf") {
                let target = workspaces; Task { await target.collectOnShelf() }
            }.disabled(locked || !workspaces.canCollectOnShelf)
            Button("Copy Shelf Items to Active Pane…") { workspaces.reviewShelf(move: false) }
                .disabled(locked || !workspaces.canCopyShelf)
            Button("Move Shelf Items to Active Pane…") { workspaces.reviewShelf(move: true) }
                .disabled(locked || !workspaces.canMoveShelf)
            Toggle("Show Transfer Queue", isOn: Binding(get: { workspaces.transferQueueVisible }, set: { workspaces.transferQueueVisible = $0 }))
                .disabled(locked)
            Toggle("Show Activity", isOn: Binding(get: { workspaces.activityVisible }, set: { workspaces.activityVisible = $0 }))
                .disabled(locked)
            Toggle("Show Inspector", isOn: Binding(get: { workspaces.inspectorVisible }, set: { workspaces.inspectorVisible = $0 }))
                .keyboardShortcut("i", modifiers: .command)
                .disabled(locked || !workspaces.allowsInteraction)
            Toggle("Filter Current Folder", isOn: Binding(get: { browser.isFilterVisible }, set: { visible in
                browser.isFilterVisible = visible
                if !visible { browser.filterText = "" }
            }))
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(locked || browser.currentURL == nil || operations.navigationLocked)
            Divider()
            Menu("File View") {
                ForEach(BrowserViewMode.allCases) { mode in
                    Toggle(mode.title, isOn: Binding(get: { panes.activePane.activeTab.viewMode == mode }, set: { value in
                        if value { panes.activePane.activeTab.viewMode = mode }
                    }))
                }
            }.disabled(locked || !workspaces.canManage)
            Button("New Pane Tab") { panes.addTab() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(locked || !workspaces.canManage || !panes.activePane.canChangeTabs || panes.activePane.tabs.count >= 16)
            Button("Close Pane Tab") {
                let owner = panes, pane = owner.activePane, tabID = pane.activeTabID
                Task { await owner.closeTab(tabID, in: pane) }
            }
                .keyboardShortcut("w", modifiers: [.command, .control])
                .disabled(locked || !workspaces.canManage || !panes.activePane.canChangeTabs || panes.activePane.tabs.count <= 1)
            Button(panes.zoomedPaneID == nil ? "Zoom Active Pane" : "Restore Pane Layout") { panes.toggleZoom() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(locked || !workspaces.canManage || panes.layout == .onePane)
            Divider()
            ForEach(PaneLayout.allCases) { layout in
                Toggle(layout.title, isOn: Binding(get: { panes.layout == layout }, set: { selected in
                    if selected { panes.setLayout(layout) }
                }))
                .keyboardShortcut(layout == .onePane ? "1" : layout == .quad ? "4" : "2",
                                  modifiers: layout == .horizontalSplit ? [.command, .shift] : .command)
                .disabled(locked || !workspaces.canManage || !panes.canChangeLayout)
            }
            Divider()
            Button("Next Pane") { panes.cyclePane() }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled(locked || !workspaces.canManage || panes.visiblePanes.count == 1 || !panes.canChangeLayout)
            Button("Previous Pane") { panes.cyclePane(backwards: true) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled(locked || !workspaces.canManage || panes.visiblePanes.count == 1 || !panes.canChangeLayout)
        }
    }

    // Capture the originating window/pane before scheduling asynchronous work.
    // A focus change between the menu click and Task execution cannot retarget it.
    private func runBrowser(_ action: @escaping @MainActor (FileBrowserViewModel) async -> Void) {
        let target = browser
        Task { await action(target) }
    }
    private func runOperations(_ action: @escaping @MainActor (FileOperationsViewModel) async -> Void) {
        let target = operations
        Task { await action(target) }
    }
    private var undoTitle: String {
        guard !locked, let entry = workspaces.undoTarget else { return String(localized: "Undo") }
        return String(localized: "Undo “\(entry.role == .original ? entry.actionTitle : entry.title)”")
    }
    private var redoTitle: String {
        guard !locked, let entry = workspaces.redoTarget else { return String(localized: "Redo") }
        return String(localized: "Redo “\(entry.actionTitle)”")
    }

    /// While a text field or text view is being edited, Undo/Redo belong to it.
    @MainActor private static func sendToTextEditor(redo: Bool) -> Bool {
        guard let responder = NSApp.keyWindow?.firstResponder, responder is NSText else { return false }
        return NSApp.sendAction(Selector(redo ? "redo:" : "undo:"), to: nil, from: nil)
    }

    private func runWorkspace(_ action: @escaping @MainActor (WorkspaceViewModel) async -> Void) {
        let target = workspaces
        Task { await action(target) }
    }

}
