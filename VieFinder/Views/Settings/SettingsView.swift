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
                        }
                    }.formStyle(.grouped).toggleStyle(.checkbox)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Divider()
            Text("Changes are saved on this Mac.").font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
        }.frame(width: 760, height: 730).accessibilityIdentifier("caseFinderSettings")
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
                Text("Applies only when a Workspace is created. Saved Workspaces keep their own layout and policy.")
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
                }.accessibilityIdentifier("defaultBrowserViewMode")
                Toggle("Show hidden files", isOn: $viewModel.defaultShowHiddenFiles).accessibilityIdentifier("defaultShowHiddenFiles")
                hint("Includes files whose names start with a dot. New Workspaces use this default; each pane keeps its own view and hidden-file setting.")
            } header: { Text("New Panes") }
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
                hint("Rereads regular files after Copy or Duplicate and compares their SHA-256 hashes. Folders, packages and links keep the existing copy process; folder contents are not verified by this option.")
                hint("Every hash in VieFinder uses SHA-256. Copy as Evidence always runs its own verification.")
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
            Section("Privacy") {
                Label("Local processing", systemImage: "laptopcomputer")
                hint("Hashing, search and the Activity Log run on this Mac. VieFinder never sends logs or document contents anywhere on its own.")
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
}
