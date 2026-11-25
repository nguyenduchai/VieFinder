import SwiftUI

struct MainWindow: View {
    let viewModel: MainWindowViewModel
    @Bindable var workspaces: WorkspaceViewModel
    private var panes: PaneContainerViewModel { workspaces.panes }
    private var browser: FileBrowserViewModel { panes.activePane.browser }
    private var operations: FileOperationsViewModel { panes.activePane.operations }

    private var blocked: Bool { !workspaces.isReady || workspaces.isRestoring || workspaces.isTerminating }

    var body: some View {
        // The split view is the window's root so macOS 26 can float the sidebar,
        // toolbar and inspector as Liquid Glass over the content.
        NavigationSplitView(columnVisibility: Binding(get: { workspaces.sidebarVisible ? .all : .detailOnly },
                                                     set: { workspaces.sidebarVisible = $0 != .detailOnly })) {
            SidebarView(browser: browser, workspaces: workspaces)
                .disabled(blocked || panes.isBusy || operations.navigationLocked || browser.isChoosingFolder)
        } detail: {
            withDrawer(detailContent.disabled(blocked))
                .inspector(isPresented: Binding(get: { workspaces.inspectorVisible && !workspaces.embeddedSearch },
                                                set: { if !workspaces.embeddedSearch { workspaces.inspectorVisible = $0 } })) {
                    InspectorView(model: workspaces.inspector, items: browser.isLoading || panes.isBusy ? [] : workspaces.previewItems,
                                  defaultHashAlgorithm: workspaces.library.settings.defaultHashAlgorithm)
                        .id(panes.activePaneID)
                        .id(panes.activePane.activeTabID)
                        .id(workspaces.activeWorkspaceID)
                        .disabled(blocked)
                        .inspectorColumnWidth(min: 240, ideal: 280, max: 420)
                }
                .safeAreaInset(edge: .top, spacing: 0) { notices }
                .modifier(ActivityUndoSheetHost(workspaces: workspaces))
        }
        .frame(minWidth: workspaces.minimumContentSize.width, minHeight: workspaces.minimumContentSize.height)
        .navigationTitle(browser.currentURL?.lastPathComponent ?? AppIdentity.displayName)
        .navigationSubtitle("\(workspaces.activeWorkspace.displayName) · \(workspaces.activeWorkspace.storagePolicy.title)")
        .onAppear {
            viewModel.windowDidAppear()
        }
        .sheet(isPresented: Binding(get: { workspaces.comparison != nil }, set: { if !$0 { workspaces.closeComparison() } })) {
            if let model = workspaces.comparison { FolderCompareView(model: model) { workspaces.closeComparison() } }
        }
        .sheet(isPresented: Binding(get: { workspaces.duplicateFinder != nil }, set: { if !$0 { workspaces.closeDuplicateFinder() } })) {
            if let model = workspaces.duplicateFinder { DuplicateFinderView(model: model) { workspaces.closeDuplicateFinder() } }
        }
        .sheet(item: $workspaces.namePrompt) { prompt in
            WorkspaceNameSheet(model: workspaces, prompt: prompt)
        }
        .sheet(isPresented: Binding(get: { workspaces.batchRename != nil }, set: { if !$0 { workspaces.closeBatchRename() } })) {
            if let model = workspaces.batchRename { BatchRenameView(model: model) { workspaces.closeBatchRename() } }
        }
        .sheet(isPresented: Binding(get: { workspaces.fileSearch != nil && !workspaces.embeddedSearch }, set: { if !$0 && !workspaces.embeddedSearch { workspaces.closeSearch() } })) {
            if let model = workspaces.fileSearch { FileSearchView(model: model) { workspaces.closeSearch() } }
        }
        .sheet(isPresented: $workspaces.commandPaletteVisible, onDismiss: workspaces.performPendingCommand) {
            CommandPaletteView(commands: workspaces.paletteCommands, locations: workspaces.paletteLocations,
                               choose: workspaces.chooseCommand, chooseLocation: workspaces.chooseLocation,
                               close: { workspaces.commandPaletteVisible = false })
        }
        .sheet(isPresented: $workspaces.goToFolderVisible, onDismiss: workspaces.performPendingGoTo) {
            GoToFolderView(suggestions: workspaces.folderSuggestions, paneNumber: panes.activePane.number,
                           choose: workspaces.chooseGoTo, close: { workspaces.goToFolderVisible = false })
        }
        .sheet(item: $workspaces.shelfReview, onDismiss: { Task { await workspaces.performPendingShelf() } }) { review in
            FileShelfReviewView(review: review, cancel: { workspaces.shelfReview = nil },
                               confirm: { workspaces.confirmShelf(review) })
        }
        .sheet(isPresented: Binding(get: { workspaces.ocr != nil }, set: { if !$0 { workspaces.closeOCR() } })) {
            if let model = workspaces.ocr { OCRView(model: model) { workspaces.closeOCR() } }
        }
        .sheet(isPresented: Binding(get: { workspaces.documentTools != nil }, set: { if !$0 { workspaces.closeDocumentTools() } })) {
            if let model = workspaces.documentTools { DocumentToolsView(model: model) { workspaces.closeDocumentTools() } }
        }
        .alert("Unable to Delete Workspace", isPresented: Binding(get: { workspaces.ocrDeletionFailure != nil }, set: { if !$0 { workspaces.ocrDeletionFailure = nil } })) {
            Button("OK") { workspaces.ocrDeletionFailure = nil }
        } message: { Text(workspaces.ocrDeletionFailure ?? "") }
        .alert("Delete Smart Folder?", isPresented: Binding(get: { workspaces.searchRemoval != nil }, set: { if !$0 { workspaces.searchRemoval = nil } }), presenting: workspaces.searchRemoval) { saved in
            Button("Cancel", role: .cancel) { workspaces.searchRemoval = nil }
            Button("Delete Smart Folder", role: .destructive) {
                let library = workspaces.library, workspaceID = workspaces.activeWorkspaceID
                workspaces.searchRemoval = nil
                Task { await library.deleteSearch(saved.id, from: workspaceID) }
            }
        } message: { saved in Text("Delete “\(saved.name)” and its saved query? Files on disk are kept.") }
        .alert("Delete Workspace?", isPresented: Binding(get: { workspaces.deletionCandidate != nil }, set: { if !$0 { workspaces.deletionCandidate = nil } }), presenting: workspaces.deletionCandidate) { candidate in
            Button("Cancel", role: .cancel) { workspaces.deletionCandidate = nil }
            Button("Delete Workspace", role: .destructive) {
                Task { await workspaces.delete(candidate.id) }
            }
        } message: { candidate in
            Text("Delete “\(candidate.name)”, its saved pane state and local OCR index? Files and folders on disk are kept.")
        }
        .alert("Remove Evidence Protection?", isPresented: Binding(get: { workspaces.evidenceRemoval != nil }, set: { if !$0 { workspaces.evidenceRemoval = nil } }), presenting: workspaces.evidenceRemoval) { source in
            Button("Cancel", role: .cancel) { workspaces.evidenceRemoval = nil }
            Button("Remove Protection", role: .destructive) {
                workspaces.evidenceRemoval = nil
                let library = workspaces.library
                Task { await library.removeEvidence(source.id) }
            }
        } message: { source in
            Text("Allow VieFinder to write to \(source.url.path) in every Workspace and window? This protection applies within VieFinder and is not a hardware write blocker.")
        }
        .toolbar {
            ToolbarItem {
                Picker("Workspace", selection: Binding(get: { workspaces.activeWorkspaceID }, set: { id in
                    let target = workspaces; Task { await target.select(id) }
                })) {
                    ForEach(workspaces.workspaces) { Text(verbatim: $0.displayName).tag($0.id) }
                }.labelsHidden().frame(minWidth: 120, maxWidth: 220).disabled(!workspaces.canManage)
                    .help(workspaces.activeWorkspace.displayName)
                    .accessibilityIdentifier("workspacePicker")
            }
            // Navigation lives on each pane's own row; the window toolbar keeps
            // only Workspace-wide controls so commands never target an ambiguous pane.
            ToolbarItem {
                // Natural segment widths: a forced frame clipped the selection and the Gallery glyph.
                Picker("File view", selection: Binding(get: { panes.activePane.activeTab.viewMode }, set: { panes.activePane.activeTab.viewMode = $0 })) {
                    ForEach(BrowserViewMode.allCases) { mode in
                        Image(systemName: mode.symbol)
                            .accessibilityLabel(mode.title)
                            .tag(mode).help(mode.title)
                    }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    .disabled(!workspaces.canManage).accessibilityIdentifier("browserViewMode")
            }
            ToolbarItem {
                Menu {
                    ForEach(PaneLayout.allCases) { layout in Button(layout.title) { panes.setLayout(layout) } }
                    Divider()
                    Button(panes.zoomedPaneID == nil ? String(localized: "Zoom Active Pane") : String(localized: "Restore Pane Layout")) { panes.toggleZoom() }
                        .disabled(panes.layout == .onePane)
                } label: { Label("Pane Layout", systemImage: "rectangle.split.2x1") }
                    .disabled(!workspaces.canManage).accessibilityIdentifier("paneLayoutMenu")
            }
            ToolbarItem {
                Button { workspaces.openCentralSearch() } label: { Label("Search", systemImage: "magnifyingglass") }
                    .help("Search this Workspace by filename or explicitly indexed text").accessibilityIdentifier("openFileSearch")
                    .disabled(!workspaces.canOpenSearch)
            }
            ToolbarItem {
                Menu {
                    Button("PDF Tools…") { workspaces.openDocumentTools(.pdf) }
                    Button("Archive Browser & ZIP…") { workspaces.openDocumentTools(.archive) }
                    Button("OCR & Indexed Text…") { workspaces.openOCR() }
                    Divider()
                    Button("Compare Folders…") { workspaces.openComparison() }
                    Button("Duplicate Finder…") { workspaces.openDuplicateFinder() }
                    Button("Batch Rename…") { workspaces.openBatchRename() }.disabled(!workspaces.canBatchRename)
                } label: { Label("Tools", systemImage: "wrench.and.screwdriver").labelStyle(.titleAndIcon) }
                    .disabled(!workspaces.canManage || workspaces.library.hasPendingInteraction).accessibilityIdentifier("documentToolsMenu")
            }
            ToolbarItem {
                Button { workspaces.inspectorVisible.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
                    .help("Show or hide Inspector (⌘I)").accessibilityIdentifier("toggleInspector")
                    .disabled(!workspaces.allowsInteraction)
            }
        }
    }

    @ViewBuilder private var detailContent: some View {
        if workspaces.embeddedSearch {
            WorkspaceSearchView(workspaces: workspaces)
        } else {
            PaneContainerView(container: panes)
                .id(workspaces.activeWorkspaceID)
        }
    }

    @ViewBuilder private var notices: some View {
        VStack(spacing: 0) {
            if let issue = workspaces.loadFailure {
                persistenceNotice(String(localized: "Unable to load Workspaces: \(issue)"), button: String(localized: "Retry Load")) {
                    if let reload = workspaces.library.retryLoadWindows { await reload() }
                    else { await workspaces.start() }
                }
            } else if let issue = workspaces.saveFailure {
                persistenceNotice(String(localized: "Unable to save Workspaces: \(issue)"), button: String(localized: "Retry Save")) { _ = await workspaces.flush() }
            }
            if let issue = workspaces.accessIssue {
                Text(issue).font(.callout).foregroundStyle(.secondary).padding(8)
            }
        }
        .background { if workspaces.loadFailure != nil || workspaces.saveFailure != nil || workspaces.accessIssue != nil { Rectangle().fill(.bar) } }
    }

    /// The Shelf/Transfers drawer floats as a glass bar over the panes on macOS 26;
    /// earlier systems keep the docked bar.
    @ViewBuilder private func withDrawer<Content: View>(_ content: Content) -> some View {
        if !workspaces.drawerVisible {
            content
        } else if #available(macOS 26.0, *) {
            content.safeAreaBar(edge: .bottom) {
                drawer.padding(.horizontal, 12).padding(.bottom, 10)
            }
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) { Divider(); drawer }
            }
        }
    }

    private var drawer: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("Bottom panel", selection: Binding(get: { workspaces.drawer }, set: { value in
                    workspaces.drawer = value
                    switch value {
                    case .shelf: workspaces.shelfVisible = true
                    case .transfers: workspaces.transferQueueVisible = true
                    case .activity: workspaces.activityVisible = true
                    }
                })) {
                    Text("File Shelf · \(workspaces.shelf.entries.count)").tag(WorkspaceDrawer.shelf)
                    Text("Transfers · \(workspaces.library.transfers.tasks.filter(\.isPending).count)").tag(WorkspaceDrawer.transfers)
                    Text("Activity").tag(WorkspaceDrawer.activity)
                }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityIdentifier("workspaceDrawer")
                if workspaces.drawer == .shelf {
                    Button("Add Selection") { Task { await workspaces.collectOnShelf() } }
                        .disabled(!workspaces.canCollectOnShelf).accessibilityIdentifier("collectOnShelf")
                        .help("Add the active pane's selected files to the File Shelf. Original files are not copied or moved.")
                        .fixedSize()
                }
                if !workspaces.drawerExpanded { drawerSummary.padding(.leading, 2) }
                Spacer(minLength: 8)
                if workspaces.drawer == .activity {
                    Button { workspaces.showActivityLog?() } label: { Label("Open Full Log…", systemImage: "list.bullet.rectangle") }
                        .fixedSize()
                        .help("Show every recorded operation with filters, details and CSV export (⌥⌘L)")
                        .accessibilityIdentifier("openActivityLog")
                }
                Button { workspaces.drawerExpandedOverride = !workspaces.drawerExpanded } label: {
                    Label(workspaces.drawerExpanded ? String(localized: "Collapse") : String(localized: "Details"),
                          systemImage: workspaces.drawerExpanded ? "chevron.down" : "chevron.up")
                }
                .fixedSize()
                .accessibilityIdentifier("toggleDrawerDetails")
                if workspaces.drawer == .shelf {
                    Button("Hide") { workspaces.shelfVisible = false }.accessibilityIdentifier("hideShelf")
                } else if workspaces.drawer == .activity {
                    Button("Hide") { workspaces.activityVisible = false }.accessibilityIdentifier("hideActivity")
                } else {
                    Button("Hide") {
                        workspaces.transferQueueVisible = false
                        if workspaces.shelfVisible { workspaces.drawer = .shelf }
                    }.accessibilityIdentifier("hideTransferQueue")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, CaseGlass.isAvailable ? 8 : 6)
            .background { if !CaseGlass.isAvailable { Rectangle().fill(.bar) } }
            if workspaces.drawerExpanded {
                Divider()
                if workspaces.drawer == .shelf {
                    FileShelfView(workspaces: workspaces, shelf: workspaces.shelf)
                } else if workspaces.drawer == .activity {
                    ActivityDrawerView(workspaces: workspaces)
                } else {
                    TransferQueueView(manager: workspaces.library.transfers)
                }
            }
        }
        .frame(height: workspaces.drawerExpanded ? 250 : nil, alignment: .top)
        .caseGlass(in: RoundedRectangle(cornerRadius: workspaces.drawerExpanded ? 18 : 19, style: .continuous))
    }

    /// One-line status shown while the drawer is collapsed. It shows the longest
    /// wording that fits and disappears rather than being cut mid-sentence.
    @ViewBuilder private var drawerSummary: some View {
        let transfers = workspaces.library.transfers.tasks
        let pending = transfers.filter(\.isPending).count
        let undo = workspaces.undoTarget
        let todayCount = workspaces.library.activity.entries(for: workspaces.activeWorkspaceID).filter { Calendar.current.isDateInToday($0.date) }.count
        let options: [String] = workspaces.drawer == .activity
            ? (undo.map { [String(localized: "Today · \(todayCount) operations · ⌘Z undoes “\($0.actionTitle)”"), String(localized: "⌘Z undoes “\($0.actionTitle)”"), String(localized: "Today · \(todayCount) operations")] }
               ?? [String(localized: "Today · \(todayCount) operations")])
            : workspaces.drawer == .transfers
            ? (transfers.isEmpty ? [String(localized: "No transfers this session"), String(localized: "No transfers")]
                                 : [String(localized: "\(pending) pending · \(transfers.count) this session"), String(localized: "\(pending) pending")])
            : (workspaces.shelf.entries.isEmpty ? [String(localized: "Collect files from any pane, then copy or move them together"), String(localized: "Collect files from any pane")] : [])
        ViewThatFits(in: .horizontal) {
            ForEach(options, id: \.self) { text in
                Text(text).lineLimit(1).fixedSize()
            }
            Color.clear.frame(width: 0, height: 0)
        }
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityIdentifier("drawerSummary")
    }

    private func persistenceNotice(_ message: String, button: String, action: @escaping @MainActor () async -> Void) -> some View {
        HStack {
            Label(message, systemImage: "exclamationmark.triangle").textSelection(.enabled)
            Spacer()
            Button(button) { Task { await action() } }
        }.padding().accessibilityIdentifier("workspacePersistenceError")
    }
}

private struct WorkspaceNameSheet: View {
    let model: WorkspaceViewModel
    @State var prompt: WorkspaceNamePrompt
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    private var error: String? { model.nameError(prompt.name, excluding: prompt.workspaceID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(prompt.workspaceID == nil ? String(localized: "New Workspace") : String(localized: "Rename Workspace")).font(.headline)
            TextField("Workspace name", text: $prompt.name).focused($focused).accessibilityIdentifier("workspaceName")
            if let error { Text(error).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { Task { await model.submitName(prompt) } }
                    .disabled(error != nil).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 400).onAppear { focused = true }
    }
}
