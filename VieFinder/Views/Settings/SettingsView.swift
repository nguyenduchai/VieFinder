import SwiftUI
import AppKit

/// Native grouped Settings. Preferences and index IO remain in the service layer.
/// Source strings are English; translations live in Localizable.xcstrings.
struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(SettingsSection.allCases, selection: $viewModel.section) { section in
                    Label(section.title, systemImage: section.symbol)
                        .tag(section).accessibilityIdentifier("settingsSection-" + section.rawValue)
                }.listStyle(.sidebar).frame(width: 196).accessibilityIdentifier("settingsCategories")
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    Text((viewModel.section ?? .general).title).font(.title2.weight(.medium))
                        .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 4)
                    Form {
                        switch viewModel.section ?? .general {
                        case .general: general
                        case .appearance: appearance
                        case .operations: operations
                        case .storage: storage
                        case .search: search
                        case .shortcuts: shortcuts
                        case .diagnostics: diagnostics
                        }
                    }.formStyle(.grouped).toggleStyle(.checkbox)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Divider()
            Text("Changes are saved on this Mac.").font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
        }.frame(width: 760, height: 730).accessibilityIdentifier("caseFinderSettings")
            .sheet(isPresented: $viewModel.showsIndexManager) { indexManager }
    }

    private var general: some View {
        Group {
            Section {
                Picker("Interface language", selection: $viewModel.appLanguage) {
                    Text("Same as macOS").tag(AppLanguage.system)
                    Text(verbatim: "English").tag(AppLanguage.english)
                    Text(verbatim: "Tiếng Việt").tag(AppLanguage.vietnamese)
                }.accessibilityIdentifier("appLanguage")
                if viewModel.appLanguage != viewModel.launchLanguage {
                    HStack {
                        hint("The new language applies the next time VieFinder opens.")
                        Spacer()
                        Button("Quit VieFinder") { NSApp.terminate(nil) }
                            .accessibilityIdentifier("quitToApplyLanguage")
                    }
                } else {
                    hint("“Same as macOS” follows System Settings › General › Language & Region.")
                }
            } header: { Text("Language") }
            Section {
                Toggle("Restore previous session", isOn: $viewModel.restorePreviousSession)
                    .accessibilityIdentifier("restorePreviousSession")
                hint("On: reopens saved windows and Workspaces. Off: the next launch creates an empty Workspace; earlier Workspaces stay in the list.")
            } header: { Text("When VieFinder Opens") }
            Section {
                Picker("Default layout", selection: $viewModel.defaultLayout) {
                    Text("Case & documents · 2 panes").tag(PaneLayout.verticalSplit)
                    Text("One pane").tag(PaneLayout.onePane)
                    Text("Two panes, top and bottom").tag(PaneLayout.horizontalSplit)
                    Text("Review · 4 panes").tag(PaneLayout.quad)
                }.accessibilityIdentifier("defaultWorkspaceLayout")
                layoutPreview
                Toggle("Show Inspector", isOn: $viewModel.defaultInspectorVisible).accessibilityIdentifier("defaultInspectorVisible")
                Toggle("Show File Shelf", isOn: $viewModel.defaultShelfVisible).accessibilityIdentifier("defaultShelfVisible")
            } header: { Text("New Workspaces") } footer: {
                Text("Applies only when a Workspace is created. Saved Workspaces keep their own layout, tabs and policy.")
            }
        }
    }

    private var appearance: some View {
        Group {
            Section("Appearance") {
                Picker("Mode", selection: $viewModel.appearance) {
                    ForEach(ApplicationAppearance.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("applicationAppearance")
            }
            Section {
                Picker("Default view", selection: $viewModel.defaultViewMode) {
                    Text("List").tag(BrowserViewMode.list)
                    Text("Icons").tag(BrowserViewMode.icons)
                    Text("Columns").tag(BrowserViewMode.columns)
                    Text("Gallery").tag(BrowserViewMode.gallery)
                }.accessibilityIdentifier("defaultBrowserViewMode")
                Toggle("Show hidden files", isOn: $viewModel.defaultShowHiddenFiles).accessibilityIdentifier("defaultShowHiddenFiles")
                hint("Includes files whose names start with a dot. New tabs use this default; saved tabs keep their own view and hidden-file setting.")
            } header: { Text("New Tabs") }
            Section("File Preview") {
                LabeledContent("Quick Look & Inspector") { Text("Available") }
                hint("Previews files already on this Mac. Choose Download from iCloud when a file must be downloaded; macOS manages downloading and syncing.")
            }
        }
    }

    private var operations: some View {
        Group {
            Section {
                Toggle("Verify hashes after regular copies", isOn: $viewModel.verifyRegularCopies).accessibilityIdentifier("verifyRegularCopies")
                hint("Rereads regular files after Copy or Duplicate. Folders, packages and links keep the existing copy process; folder contents are not verified by this option.")
                Picker("Default hash algorithm", selection: $viewModel.defaultHashAlgorithm) {
                    ForEach(HashAlgorithm.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("defaultHashAlgorithm")
                if viewModel.defaultHashAlgorithm == .md5 {
                    hint("MD5 is for compatibility checks only. Use SHA-256 for primary integrity checks.")
                }
                hint("Applies to newly opened Hash panels and newly queued copies. Copy as Evidence always uses its own SHA-256 process.")
            } header: { Text("Copy & Hash") }
            Section("Rules in Effect") {
                LabeledContent("Move to Trash") { Text("Always confirm") }
                LabeledContent("Name conflicts") { Text("Review each operation") }
                LabeledContent("Transfer Queue") { Text("Up to \(viewModel.maximumConcurrentTransfers) independent tasks") }
            }
            Section {
                Picker("Keep entries for", selection: $viewModel.activityRetentionDays) {
                    ForEach(SettingsService.activityRetentionChoices, id: \.self) { Text("\($0) days").tag($0) }
                }.accessibilityIdentifier("activityRetention")
                LabeledContent("Entries") { Text("\(viewModel.activityEntryCount)") }
                Button("Clear Activity Log…", role: .destructive) { viewModel.showsActivityClearConfirmation = true }
                    .disabled(viewModel.activityEntryCount == 0)
                    .accessibilityIdentifier("clearActivityLog")
                hint("Records renames, moves, copies, new folders, Trash and Evidence copies, kept on this Mac only. Undo (⌘Z) can reverse the 50 most recent operations for 7 days after checking each item. It is an operational log, not a legal audit trail.")
            } header: { Text("Activity Log · ⌥⌘L") }
            .confirmationDialog("Clear the Activity Log?", isPresented: $viewModel.showsActivityClearConfirmation) {
                Button("Clear Activity Log", role: .destructive) { viewModel.clearActivityLog() }
            } message: { Text("Every entry is removed and recorded operations can no longer be undone from VieFinder. Files are not changed.") }
            Section("Evidence Sources") {
                Label("Protection per source", systemImage: "lock.shield")
                hint("Evidence protection blocks Rename, Delete, Move and writes into the source within VieFinder. Mark a source with File › Mark Current Folder as Evidence Source; remove protection per source in File › Evidence Sources, with confirmation.")
                hint("This protection works at the app level; other apps and the system still follow macOS permissions.")
            }
        }
    }

    private var storage: some View {
        Group {
            Section {
                Picker("New Workspaces", selection: $viewModel.defaultStoragePolicy) {
                    ForEach(StoragePolicy.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("defaultStoragePolicy")
                hint(storageExplanation)
            } header: { Text("Default Storage Policy") } footer: {
                Text("Saved Workspaces keep their own policy. Change the current Workspace's policy from the sidebar or Workspace › Storage Policy.")
            }
            Section("Access & iCloud") {
                Label("Access granted per folder", systemImage: "folder.badge.person.crop")
                hint("Choose Open Folder… and confirm the folder in the macOS dialog. Write access is checked when an operation runs; a storage policy never grants access by itself.")
                Label("iCloud & external disks", systemImage: "externaldrive")
                hint("macOS syncs iCloud. Use Download from iCloud to request a download. External disks are accessed through the access you grant; you may need to choose them again after they disconnect.")
            }
        }
    }

    private var search: some View {
        Group {
            Section("Workspace Search · ⌃⌘F") {
                Picker("Default mode", selection: $viewModel.defaultSearchMode) {
                    Text("Names & file info").tag(WorkspaceSearchMode.filenames)
                    Text("Indexed text & OCR").tag(WorkspaceSearchMode.indexedText)
                }.accessibilityIdentifier("defaultSearchMode")
                hint("Text mode reads the Workspace's local index. Opening search only prepares it; click Search to run.")
            }
            Section("Text Recognition") {
                Label("OCR on this Mac", systemImage: "text.viewfinder")
                hint("Choose documents and languages in OCR & Indexed Text before running. Recognized text is stored separately; source documents stay unchanged.")
                HStack {
                    Text("Indexes per Workspace")
                    Spacer()
                    Button("Manage…") { viewModel.openIndexManager() }
                        .disabled(!viewModel.canOpenIndexManager)
                        .help("Finish open operations or dialogs to manage indexes.")
                        .accessibilityIdentifier("manageOCRIndexes")
                }
            }
        }
    }

    private var shortcuts: some View {
        Section {
            shortcut("Workspace Search", "⌃ ⌘ F")
            shortcut("Advanced Filename Search", "⌘ F")
            shortcut("Quick Open & Commands", "⌃ ⌘ P")
            shortcut("Go to Folder", "⇧ ⌘ G")
            shortcut("Filter Current Folder", "⌥ ⌘ F")
            shortcut("New Pane Tab", "⌘ T")
            shortcut("Close Pane Tab", "⌃ ⌘ W")
            shortcut("Show / Hide Inspector", "⌘ I")
            shortcut("Zoom / Restore Pane", "⇧ ⌘ ↵")
            shortcut("Four-pane layout", "⌘ 4")
            shortcut("Next pane", "⌃ ⇥")
        } header: { Text("Available Commands") } footer: { Text("Shortcuts are listed for reference. The matching commands are in the app's menus.") }
    }

    private var diagnostics: some View {
        Group {
            Section("Local Log") {
                Picker("Logging level", selection: $viewModel.loggingLevel) {
                    ForEach(LoggingLevel.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("loggingLevelPicker")
                hint("Diagnostics stay on this Mac in Apple Unified Logging. Off stops new diagnostic logging; operation and evidence records are managed by each process.")
            }
            Section("Privacy") {
                Label("Local processing", systemImage: "laptopcomputer")
                hint("OCR, hashing and document tools run on this Mac. VieFinder never sends logs or document contents anywhere on its own.")
            }
        }
    }

    private var layoutPreview: some View {
        VStack(spacing: 3) {
            HStack(alignment: .top, spacing: 3) {
                VStack(spacing: 3) {
                    if viewModel.defaultLayout == .quad {
                        HStack(spacing: 3) { sample("Pane 1"); sample("Pane 2") }
                        HStack(spacing: 3) { sample("Pane 3"); sample("Pane 4") }
                    } else if viewModel.defaultLayout == .horizontalSplit {
                        sample("Pane 1"); sample("Pane 2")
                    } else {
                        HStack(spacing: 3) {
                            sample("Pane 1")
                            if viewModel.defaultLayout == .verticalSplit { sample("Pane 2") }
                        }
                    }
                }
                if viewModel.defaultInspectorVisible { sample("Inspector").frame(width: 100) }
            }
            if viewModel.defaultShelfVisible { sample("File Shelf").frame(height: 23) }
        }.frame(height: 110).padding(.vertical, 4).accessibilityElement(children: .ignore)
            .accessibilityLabel("Layout preview")
            .accessibilityValue(layoutPreviewValue)
            .accessibilityIdentifier("settingsLayoutPreview")
    }
    private var layoutPreviewValue: String {
        let panes = viewModel.defaultLayout.paneCount
        let inspector = viewModel.defaultInspectorVisible ? String(localized: "on") : String(localized: "off")
        let shelf = viewModel.defaultShelfVisible ? String(localized: "on") : String(localized: "off")
        return String(localized: "Panes: \(panes); Inspector \(inspector); File Shelf \(shelf)")
    }
    private func sample(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary).padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
    }
    private var storageExplanation: LocalizedStringKey {
        switch viewModel.defaultStoragePolicy {
        case .localOnly: "Allows writes to local folders and external disks. Blocks writes to recognized cloud locations."
        case .iCloudAllowed: "Allows writes to local folders, external disks and iCloud. Blocks other recognized cloud locations."
        case .unrestricted: "Allows writes to any location macOS permits. Evidence protection still applies."
        }
    }
    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func shortcut(_ title: LocalizedStringKey, _ keys: String) -> some View {
        LabeledContent { Text(verbatim: keys).monospaced() } label: { Text(title) }
    }

    private var indexManager: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("OCR Indexes").font(.title2)
            Picker("Workspace", selection: $viewModel.selectedIndexWorkspaceID) {
                ForEach(viewModel.workspaces) { Text(verbatim: $0.name).tag(Optional($0.id)) }
            }.disabled(viewModel.isClearingIndex || viewModel.showsIndexClearConfirmation)
                .accessibilityIdentifier("settingsIndexWorkspace")
            if viewModel.isLoadingIndex { ProgressView("Reading index…").controlSize(.small) }
            else {
                Text("Documents: \(viewModel.indexedDocuments.count) · Pages / image frames: \(viewModel.indexedDocuments.reduce(0) { $0 + $1.pageCount })")
                    .accessibilityIdentifier("settingsIndexSummary")
            }
            List(viewModel.indexedDocuments, id: \.source.key) { document in
                LabeledContent { Text("Pages: \(document.pageCount)") } label: { Text(verbatim: document.source.url.lastPathComponent) }
            }.accessibilityIdentifier("settingsIndexDocuments")
            if let message = viewModel.indexMessage {
                Text(message).font(.callout).textSelection(.enabled).accessibilityIdentifier("settingsIndexMessage")
            }
            hint("Clearing an index removes only the local OCR text and mappings of the selected Workspace. Source documents stay unchanged and can be indexed again from the OCR tool.")
            HStack {
                Button("Clear Index…", role: .destructive) { viewModel.requestIndexClear() }
                    .disabled(!viewModel.canManageIndex).accessibilityIdentifier("settingsClearIndex")
                Spacer()
                Button("Done") { viewModel.showsIndexManager = false }
                    .disabled(viewModel.isClearingIndex || viewModel.showsIndexClearConfirmation)
                    .keyboardShortcut(.cancelAction).accessibilityIdentifier("settingsIndexDone")
            }
        }.padding(22).frame(width: 560, height: 500)
            .task(id: viewModel.selectedIndexWorkspaceID) { await viewModel.loadIndex() }
            .interactiveDismissDisabled(viewModel.isClearingIndex || viewModel.showsIndexClearConfirmation)
            .onDisappear { viewModel.cancelIndexClear() }
            .onChange(of: viewModel.showsIndexClearConfirmation) { _, shown in
                if !shown { viewModel.cancelIndexClear() }
            }
            .alert("Clear OCR Index?", isPresented: $viewModel.showsIndexClearConfirmation) {
                Button("Cancel", role: .cancel) { viewModel.cancelIndexClear() }
                Button("Clear Index", role: .destructive) { viewModel.confirmIndexClear() }
            } message: {
                Text("Removes the saved OCR text of “\(viewModel.indexClearCandidate?.name ?? "")”. Source documents stay unchanged.")
            }
    }
}
