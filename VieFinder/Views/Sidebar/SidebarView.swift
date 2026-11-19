import SwiftUI

struct SidebarView: View {
    let browser: FileBrowserViewModel
    let workspaces: WorkspaceViewModel

    var body: some View {
        List {
            Section("Workspaces") {
                ForEach(workspaces.workspaces) { workspace in
                    Button { Task { await workspaces.select(workspace.id) } } label: {
                        Label(workspace.name, systemImage: "square.grid.2x2")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .disabled(!workspaces.canManage)
                    .accessibilityIdentifier("workspace-\(workspace.id)")
                    .contextMenu {
                        Button("Open in New Window") { workspaces.library.openWorkspaceWindow?(workspace.id) }
                            .disabled(!workspaces.canManage)
                    }
                    .listRowBackground(workspaces.activeWorkspaceID == workspace.id ? Color.accentColor.opacity(0.15) : Color.clear)
                }
                Button { workspaces.promptForName(rename: false) } label: { Label("New Workspace…", systemImage: "plus") }
                    .disabled(!workspaces.canManage)
                    .accessibilityIdentifier("newWorkspace")
            }
            Section("Favorites") {
                ForEach(FavoriteLocation.allCases) { location in
                    Button {
                        Task { await browser.openFavorite(location) }
                    } label: {
                        Label(location.title, systemImage: location.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .disabled(browser.isChoosingFolder)
                    .accessibilityIdentifier("favorite-\(location.rawValue)")
                    .listRowBackground(browser.currentURL == browser.favoriteURL(location) ? Color.accentColor.opacity(0.15) : Color.clear)
                }
            }
            if !workspaces.activeWorkspace.smartFolders.isEmpty {
                Section("Smart Folders") {
                    ForEach(workspaces.activeWorkspace.smartFolders) { saved in
                        Button { workspaces.openSearch(saved) } label: {
                            Label(saved.name, systemImage: "folder.badge.gearshape").frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain).disabled(!workspaces.canOpenSearch).accessibilityIdentifier("smartFolder-\(saved.id)")
                            .contextMenu { Button("Delete Smart Folder…") { workspaces.searchRemoval = saved }.disabled(!workspaces.canManage) }
                    }
                }
            }
            Section("Storage") {
                Button { Task { await browser.openICloudDrive() } } label: {
                    Label("iCloud Drive", systemImage: "icloud").frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(!browser.canChooseFolder)
                .help("Choose iCloud Drive in the macOS folder panel. Availability and access depend on your Mac and account.")
                .accessibilityIdentifier("storage-iCloudDrive")
                ForEach(workspaces.library.storage.volumes) { volume in
                    Button { Task { await browser.openStorage(volume.url) } } label: {
                        Label { VStack(alignment: .leading) {
                            Text(volume.name).lineLimit(1)
                            Text(volume.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        } } icon: { Image(systemName: volume.symbol) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .disabled(!browser.canChooseFolder)
                    .help(volume.url.path)
                    .accessibilityIdentifier("storage-volume-\(volume.url.path)")
                }
                Button("Refresh Storage") { Task { await workspaces.library.storage.refresh() } }
                    .disabled(workspaces.library.storage.isRefreshing)
                    .accessibilityIdentifier("refreshStorage")
                if let failure = workspaces.library.storage.failure {
                    Text(failure).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Storage Policy") {
                Text(workspaces.activeWorkspace.storagePolicy.title)
                    .accessibilityIdentifier("workspacePolicy")
                Text(workspaces.activeWorkspace.storagePolicy.explanation)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(workspaces.activeWorkspace.storagePolicy.explanation)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(AppIdentity.displayName)
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
    }
}
