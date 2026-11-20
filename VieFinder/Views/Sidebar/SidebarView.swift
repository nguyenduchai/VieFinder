import SwiftUI

/// Sidebar: Workspaces, Favorites, Evidence Sources, Locations and Saved Searches as
/// collapsible system sections, with the Workspace storage policy as a footer chip.
struct SidebarView: View {
    let browser: FileBrowserViewModel
    let workspaces: WorkspaceViewModel

    @State private var showsWorkspaces = true
    @State private var showsFavorites = true
    @State private var showsEvidence = true
    @State private var showsLocations = true
    @State private var showsSearches = true

    private var evidenceSources: [EvidenceSource] { workspaces.library.evidence.sources }
    private var smartFolders: [SavedFileSearch] { workspaces.activeWorkspace.smartFolders }

    var body: some View {
        List {
            Section(isExpanded: $showsWorkspaces) {
                ForEach(workspaces.workspaces) { workspace in
                    row(selected: workspaces.activeWorkspaceID == workspace.id) {
                        Task { await workspaces.select(workspace.id) }
                    } label: {
                        Label(workspace.displayName, systemImage: "briefcase")
                    }
                    .disabled(!workspaces.canManage)
                    .accessibilityIdentifier("workspace-\(workspace.id)")
                    .contextMenu {
                        Button("Open in New Window") { workspaces.library.openWorkspaceWindow?(workspace.id) }
                            .disabled(!workspaces.canManage)
                    }
                }
            } header: {
                header("Workspaces") {
                    Button { workspaces.promptForName(rename: false) } label: { Image(systemName: "plus") }
                        .help("New Workspace…").accessibilityLabel("New Workspace…")
                        .disabled(!workspaces.canManage)
                        .accessibilityIdentifier("newWorkspace")
                }
            }

            Section(isExpanded: $showsFavorites) {
                ForEach(FavoriteLocation.allCases) { location in
                    row(selected: browser.currentURL != nil && browser.currentURL == browser.favoriteURL(location)) {
                        Task { await browser.openFavorite(location) }
                    } label: {
                        Label(location.title, systemImage: location.symbol)
                    }
                    .disabled(browser.isChoosingFolder)
                    .accessibilityIdentifier("favorite-\(location.rawValue)")
                }
            } header: { header("Favorites") }

            if !evidenceSources.isEmpty {
                Section(isExpanded: $showsEvidence) {
                    ForEach(evidenceSources) { source in
                        row(selected: browser.currentURL.map { storageContains(source.url, $0) } ?? false) {
                            Task { await browser.navigate(to: source.url) }
                        } label: {
                            HStack(spacing: 6) {
                                Label(source.url.lastPathComponent.isEmpty ? source.url.path : source.url.lastPathComponent,
                                      systemImage: "lock.doc")
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.orange)
                                    .accessibilityLabel("Read only")
                            }
                        }
                        .disabled(browser.isChoosingFolder)
                        .help(source.url.path)
                        .accessibilityIdentifier("evidence-\(source.id)")
                        .contextMenu {
                            Button("Remove Protection…") { workspaces.evidenceRemoval = source }
                                .disabled(!workspaces.canManage)
                        }
                    }
                } header: { header("Evidence Sources") }
            }

            Section(isExpanded: $showsLocations) {
                row(selected: false) {
                    Task { await browser.openICloudDrive() }
                } label: {
                    Label("iCloud Drive", systemImage: "icloud")
                }
                .disabled(!browser.canChooseFolder)
                .help("Choose iCloud Drive in the macOS folder panel. Availability and access depend on your Mac and account.")
                .accessibilityIdentifier("storage-iCloudDrive")
                ForEach(workspaces.library.storage.volumes) { volume in
                    row(selected: browser.currentURL.map { storageContains(volume.url, $0) && volume.isInternal != true } ?? false) {
                        Task { await browser.openStorage(volume.url) }
                    } label: {
                        volumeLabel(volume)
                    }
                    .disabled(!browser.canChooseFolder)
                    .help(volume.url.path)
                    .accessibilityIdentifier("storage-volume-\(volume.url.path)")
                }
                if let failure = workspaces.library.storage.failure {
                    Text(failure).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                header("Locations") {
                    Button { Task { await workspaces.library.storage.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .help("Refresh Storage").accessibilityLabel("Refresh Storage")
                        .disabled(workspaces.library.storage.isRefreshing)
                        .accessibilityIdentifier("refreshStorage")
                }
            }

            if !smartFolders.isEmpty {
                Section(isExpanded: $showsSearches) {
                    ForEach(smartFolders) { saved in
                        row(selected: false) { workspaces.openSearch(saved) } label: {
                            Label(saved.name, systemImage: "magnifyingglass")
                        }
                        .disabled(!workspaces.canOpenSearch)
                        .accessibilityIdentifier("smartFolder-\(saved.id)")
                        .contextMenu { Button("Delete Smart Folder…") { workspaces.searchRemoval = saved }.disabled(!workspaces.canManage) }
                    }
                } header: { header("Saved Searches") }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { policyChip }
        .navigationTitle(AppIdentity.displayName)
        .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
    }

    // MARK: Building blocks

    private func header(_ title: LocalizedStringKey) -> some View {
        header(title) { EmptyView() }
    }

    private func header<Action: View>(_ title: LocalizedStringKey, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer(minLength: 4)
            action()
                .buttonStyle(.borderless)
                .imageScale(.small)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
    }

    private func row<Content: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Content) -> some View {
        Button(action: action) {
            label().frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            selected ? RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.09)).padding(.horizontal, 10) : nil
        )
        .fontWeight(selected ? .semibold : .regular)
    }

    private func volumeLabel(_ volume: StorageVolume) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(volume.name).lineLimit(1).truncationMode(.middle)
                    if let used = volume.usedFraction, let total = volume.totalCapacity, let available = volume.availableCapacity {
                        Capsule().fill(.quaternary)
                            .frame(height: 4)
                            .overlay(alignment: .leading) {
                                GeometryReader { geometry in
                                    Capsule().fill(used > 0.9 ? Color.orange : Color.accentColor)
                                        .frame(width: max(4, geometry.size.width * used))
                                }
                            }
                        Text("\(Self.bytes(available)) free of \(Self.bytes(total))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text(volume.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.vertical, 3)
            } icon: {
                Image(systemName: volume.symbol)
            }
            if volume.isEjectable == true || volume.isRemovable == true {
                Spacer(minLength: 4)
                Button { Task { await workspaces.library.storage.eject(volume) } } label: {
                    Image(systemName: "eject").imageScale(.small).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Eject \(volume.name)").accessibilityLabel("Eject \(volume.name)")
                .accessibilityIdentifier("eject-\(volume.url.path)")
            }
        }
    }

    private static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    private var policyChip: some View {
        let policy = workspaces.activeWorkspace.storagePolicy
        return Menu {
            ForEach(StoragePolicy.allCases) { option in
                Button {
                    let target = workspaces
                    Task { await target.setStoragePolicy(option) }
                } label: {
                    if option == policy { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: policy.symbol).foregroundStyle(.tint).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(policy.title).fontWeight(.semibold).accessibilityIdentifier("workspacePolicy")
                    Text(policy.summary).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .disabled(!workspaces.canManage)
        .help(policy.explanation)
        .accessibilityLabel("Storage Policy")
        .accessibilityIdentifier("storagePolicyChip")
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 12)
    }
}
