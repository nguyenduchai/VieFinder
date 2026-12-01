import Foundation

enum StoragePolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case localOnly, iCloudAllowed, unrestricted
    var id: Self { self }
    var title: String {
        switch self {
        case .localOnly: String(localized: "Local Only")
        case .iCloudAllowed: String(localized: "iCloud Allowed")
        case .unrestricted: "Unrestricted"
        }
    }
    /// One short line for the sidebar's policy chip.
    var summary: String {
        switch self {
        case .localOnly: String(localized: "Blocks copies to iCloud")
        case .iCloudAllowed: String(localized: "Local, external disks and iCloud")
        case .unrestricted: String(localized: "No storage restrictions")
        }
    }
    var symbol: String {
        switch self {
        case .localOnly: "internaldrive"
        case .iCloudAllowed: "icloud"
        case .unrestricted: "globe"
        }
    }
    var explanation: String {
        switch self {
        case .localOnly: String(localized: "Blocks writes to recognized cloud locations. Local folders and external disks are allowed.")
        case .iCloudAllowed: String(localized: "Allows local folders, external disks and iCloud. Other recognized cloud locations are blocked.")
        case .unrestricted: String(localized: "Allows writes to any location permitted by macOS.")
        }
    }
}

struct SavedPane: Codable, Equatable, Sendable {
    var id = UUID()
    var url: URL?
    var backHistory: [URL] = []
    var forwardHistory: [URL] = []
    var tabs: [SavedBrowserTab] = []
    var activeTabID: UUID?

    private enum CodingKeys: String, CodingKey { case id, url, backHistory, forwardHistory, tabs, activeTabID }
    init(id: UUID = UUID(), url: URL? = nil, backHistory: [URL] = [], forwardHistory: [URL] = [],
         tabs: [SavedBrowserTab] = [], activeTabID: UUID? = nil) {
        self.id = id; self.url = url; self.backHistory = backHistory; self.forwardHistory = forwardHistory
        self.tabs = tabs; self.activeTabID = activeTabID
    }
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        url = try values.decodeIfPresent(URL.self, forKey: .url)
        backHistory = try values.decode([URL].self, forKey: .backHistory)
        forwardHistory = try values.decode([URL].self, forKey: .forwardHistory)
        tabs = values.contains(.tabs) ? try values.decode([SavedBrowserTab].self, forKey: .tabs) : []
        activeTabID = try values.decodeIfPresent(UUID.self, forKey: .activeTabID)
        // Earlier versions allowed several tabs per pane; keep only the one that was showing.
        if tabs.count > 1 {
            let active = tabs.first { $0.id == activeTabID } ?? tabs[0]
            tabs = [active]; activeTabID = active.id
            url = active.url; backHistory = active.backHistory; forwardHistory = active.forwardHistory
        }
    }
}

/// A proportion for each native divider, independent of window dimensions.
struct PaneSplitSizes: Codable, Equatable, Sendable {
    var vertical = 0.5
    var horizontal = 0.5
    var quadRows = 0.5
    var quadTop = 0.5
    var quadBottom = 0.5

    init(vertical: Double = 0.5, horizontal: Double = 0.5, quadRows: Double = 0.5, quadTop: Double = 0.5, quadBottom: Double = 0.5) {
        self.vertical = vertical; self.horizontal = horizontal
        self.quadRows = quadRows; self.quadTop = quadTop; self.quadBottom = quadBottom
    }
    /// Format 5 saved no four-pane dividers; they start centred.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        vertical = try values.decode(Double.self, forKey: .vertical)
        horizontal = try values.decode(Double.self, forKey: .horizontal)
        quadRows = try values.decodeIfPresent(Double.self, forKey: .quadRows) ?? 0.5
        quadTop = try values.decodeIfPresent(Double.self, forKey: .quadTop) ?? 0.5
        quadBottom = try values.decodeIfPresent(Double.self, forKey: .quadBottom) ?? 0.5
    }

    var isValid: Bool {
        [vertical, horizontal, quadRows, quadTop, quadBottom].allSatisfy { $0.isFinite && $0 > 0 && $0 < 1 }
    }
}

struct Workspace: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var createdAt = Date()
    var modifiedAt = Date()
    var storagePolicy: StoragePolicy = .localOnly
    var layout: PaneLayout = .onePane
    var panes: [SavedPane] = (0..<Workspace.paneCount).map { _ in SavedPane() }
    var activePaneIndex = 0
    var splitSizes = PaneSplitSizes()
    var inspectorVisible = false
    var transferQueueVisible = false
    var shelfVisible = false
    /// Every Workspace keeps four panes; the layout decides how many are visible.
    static let paneCount = 4

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, modifiedAt, storagePolicy, layout, panes, activePaneIndex, splitSizes, inspectorVisible, transferQueueVisible, shelfVisible
    }

    init(name: String) { self.name = name }

    /// New data only. Decoding an existing Workspace never substitutes these defaults.
    static func documents(name: String) -> Workspace {
        var value = Workspace(name: name)
        value.layout = .verticalSplit; value.inspectorVisible = true; value.shelfVisible = true
        return value
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        modifiedAt = try values.decode(Date.self, forKey: .modifiedAt)
        storagePolicy = try values.decode(StoragePolicy.self, forKey: .storagePolicy)
        layout = try values.decode(PaneLayout.self, forKey: .layout)
        // Format 5 kept two panes; the other two start empty.
        panes = Array(try values.decode([SavedPane].self, forKey: .panes).prefix(Self.paneCount))
        while panes.count < Self.paneCount { panes.append(SavedPane()) }
        activePaneIndex = try values.decode(Int.self, forKey: .activePaneIndex)
        if !(0..<layout.paneCount).contains(activePaneIndex) { activePaneIndex = 0 }
        splitSizes = try values.decode(PaneSplitSizes.self, forKey: .splitSizes)
        inspectorVisible = try values.decodeIfPresent(Bool.self, forKey: .inspectorVisible) ?? false
        transferQueueVisible = try values.decodeIfPresent(Bool.self, forKey: .transferQueueVisible) ?? false
        shelfVisible = values.contains(.shelfVisible) ? try values.decode(Bool.self, forKey: .shelfVisible) : false
    }
}

struct FolderBookmark: Codable, Equatable, Sendable {
    var originalURL: URL
    var data: Data
}

struct WorkspaceArchive: Codable, Equatable, Sendable {
    /// 6: four panes (the four-pane layout is back), one view per pane, no saved searches.
    /// 5 (two panes) and earlier files are read and converted; versions that know only
    /// format 5 refuse format 6 instead of misreading it.
    static let currentVersion = 6
    var version = 1
    var workspaces: [Workspace]
    var activeWorkspaceID: UUID
    var bookmarks: [FolderBookmark] = []
    var windows: [SavedWindow] = []
    var activeWindowID: UUID?
    var evidenceSources: [EvidenceSource] = []

    private enum CodingKeys: String, CodingKey { case version, workspaces, activeWorkspaceID, bookmarks, windows, activeWindowID, evidenceSources }

    init(version: Int = 1, workspaces: [Workspace], activeWorkspaceID: UUID,
         bookmarks: [FolderBookmark] = [], windows: [SavedWindow] = [], activeWindowID: UUID? = nil, evidenceSources: [EvidenceSource] = []) {
        self.version = version; self.workspaces = workspaces; self.activeWorkspaceID = activeWorkspaceID
        self.bookmarks = bookmarks; self.windows = windows; self.activeWindowID = activeWindowID; self.evidenceSources = evidenceSources
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        guard (1...Self.currentVersion).contains(version) else { throw WorkspaceStoreError.unsupportedVersion(version) }
        workspaces = try values.decode([Workspace].self, forKey: .workspaces)
        activeWorkspaceID = try values.decode(UUID.self, forKey: .activeWorkspaceID)
        bookmarks = try values.decodeIfPresent([FolderBookmark].self, forKey: .bookmarks) ?? []
        windows = version >= 2 ? try values.decode([SavedWindow].self, forKey: .windows) : []
        activeWindowID = try values.decodeIfPresent(UUID.self, forKey: .activeWindowID)
        evidenceSources = version >= 3 ? try values.decode([EvidenceSource].self, forKey: .evidenceSources) : (try values.decodeIfPresent([EvidenceSource].self, forKey: .evidenceSources) ?? [])
    }

    func validate() throws {
        guard (1...Self.currentVersion).contains(version) else { throw WorkspaceStoreError.unsupportedVersion(version) }
        guard version >= 2 || (windows.isEmpty && activeWindowID == nil) else { throw WorkspaceStoreError.invalidData }
        guard (version >= 3 || evidenceSources.isEmpty), evidenceSources.allSatisfy(\.isValid),
              Set(evidenceSources.map(\.id)).count == evidenceSources.count else { throw WorkspaceStoreError.invalidData }
        guard !workspaces.isEmpty, Set(workspaces.map(\.id)).count == workspaces.count,
              workspaces.contains(where: { $0.id == activeWorkspaceID }),
              Set(workspaces.map { $0.name.lowercased() }).count == workspaces.count else {
            throw WorkspaceStoreError.invalidData
        }
        for workspace in workspaces {
            guard Self.validName(workspace.name), workspace.panes.count == Workspace.paneCount,
                  Set(workspace.panes.map(\.id)).count == Workspace.paneCount,
                  (0..<workspace.layout.paneCount).contains(workspace.activePaneIndex), workspace.splitSizes.isValid,
                  workspace.createdAt <= workspace.modifiedAt else { throw WorkspaceStoreError.invalidData }
            for pane in workspace.panes {
                let urls = pane.backHistory + pane.forwardHistory + (pane.url.map { [$0] } ?? [])
                guard urls.allSatisfy({ $0.isFileURL && $0.path.hasPrefix("/") }) else { throw WorkspaceStoreError.invalidData }
                if pane.tabs.isEmpty {
                    guard pane.activeTabID == nil else { throw WorkspaceStoreError.invalidData }
                } else {
                    guard version >= 4, pane.tabs.count == 1,
                          Set(pane.tabs.map(\.id)).count == pane.tabs.count,
                          pane.tabs.allSatisfy(\.hasValidURLs),
                          let active = pane.tabs.first(where: { $0.id == pane.activeTabID }),
                          active.url == pane.url, active.backHistory == pane.backHistory,
                          active.forwardHistory == pane.forwardHistory else { throw WorkspaceStoreError.invalidData }
                }
            }
        }
        guard bookmarks.allSatisfy({ $0.originalURL.isFileURL && !$0.data.isEmpty }) else { throw WorkspaceStoreError.invalidData }
        guard Set(windows.map(\.id)).count == windows.count,
              Set(windows.map(\.workspaceID)).count == windows.count,
              windows.allSatisfy({ window in workspaces.contains { $0.id == window.workspaceID } && (window.frame?.isValid ?? true) }),
              activeWindowID == nil || windows.contains(where: { $0.id == activeWindowID }) else {
            throw WorkspaceStoreError.invalidData
        }
    }

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 128 && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && name.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

enum WorkspaceStoreError: LocalizedError {
    case unsupportedVersion(Int), invalidData
    var errorDescription: String? {
        switch self {
        case let .unsupportedVersion(version): String(localized: "Workspace format \(version) is not supported by this version of VieFinder. The saved file has been preserved.")
        case .invalidData: String(localized: "The workspace file contains invalid data. It has been preserved; restore a valid copy before retrying.")
        }
    }
}


extension Workspace {
    /// The built-in default name is shown in the interface language; any other name is the user's own.
    static let defaultNames: Set<String> = ["Workspace", "Hồ sơ"]
    var displayName: String { Self.defaultNames.contains(name) ? String(localized: "Workspace") : name }
    var hasDefaultName: Bool { Self.defaultNames.contains(name) }
}
