import Foundation

enum WorkspaceCommand: String, CaseIterable, Identifiable {
    case openFolder, back, forward, up, refresh, zoom
    case onePane, sideBySide, stacked, quad, inspector, shelf, collect, copyShelf, moveShelf
    case search, batchRename, newWorkspace, renameWorkspace
    var id: Self { self }
    var title: String {
        switch self {
        case .openFolder: String(localized: "Open Folder…"); case .back: String(localized: "Back"); case .forward: String(localized: "Forward"); case .up: String(localized: "Enclosing Folder"); case .refresh: String(localized: "Refresh Folder")
        case .zoom: String(localized: "Zoom / Restore Active Pane")
        case .onePane: String(localized: "One Pane"); case .sideBySide: String(localized: "Vertical Split"); case .stacked: String(localized: "Horizontal Split"); case .quad: String(localized: "Quad Pane")
        case .inspector: String(localized: "Show / Hide Inspector"); case .shelf: String(localized: "Show File Shelf"); case .collect: String(localized: "Add Selection to File Shelf")
        case .copyShelf: String(localized: "Copy Shelf Items to Active Pane…"); case .moveShelf: String(localized: "Move Shelf Items to Active Pane…")
        case .search: String(localized: "Search"); case .batchRename: String(localized: "Batch Rename…")
        case .newWorkspace: String(localized: "New Workspace…"); case .renameWorkspace: String(localized: "Rename Workspace…")
        }
    }
    var symbol: String {
        switch self {
        case .openFolder, .up, .newWorkspace, .renameWorkspace: "folder"
        case .back: "chevron.left"; case .forward: "chevron.right"; case .refresh: "arrow.clockwise"
        case .zoom: "arrow.up.left.and.arrow.down.right"
        case .onePane: "rectangle"; case .sideBySide: "rectangle.split.2x1"; case .stacked: "rectangle.split.1x2"; case .quad: "square.grid.2x2"
        case .inspector: "sidebar.right"; case .shelf, .collect: "tray.full"; case .copyShelf, .moveShelf: "arrow.right.doc.on.clipboard"
        case .search: "magnifyingglass"; case .batchRename: "pencil"
        }
    }
}

/// A place Quick Open (⌃⌘P) can jump to. Commands stay `WorkspaceCommand`.
struct QuickOpenLocation: Identifiable, Hashable {
    enum Target: Hashable {
        case workspace(UUID)
        case folder(URL)
        case pane(UUID)
        case favorite(FavoriteLocation)
    }
    enum Group: Int, CaseIterable {
        case workspaces, recent, panes, favorites
        var title: String {
            switch self {
            case .workspaces: String(localized: "Workspaces"); case .recent: String(localized: "Recent Folders"); case .panes: String(localized: "Open Panes"); case .favorites: String(localized: "Favorites")
            }
        }
    }
    let target: Target
    let group: Group
    let title: String
    let detail: String
    let symbol: String
    var id: Target { target }
}

/// A suggestion in Go to Folder (⌘⇧G). Only locations this window already knows
/// about are suggested; a typed path still goes through the normal access checks.
struct FolderSuggestion: Identifiable, Hashable {
    enum Source: Hashable { case folder(URL), favorite(FavoriteLocation), storage(URL) }
    let source: Source
    let title: String
    let path: String
    let note: String
    let symbol: String
    var id: Source { source }
}

extension String {
    /// Case-, accent- and đ-insensitive containment, so "anh hien truong" finds "Ảnh hiện trường".
    func vieFinderMatches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        func fold(_ value: String) -> String {
            value.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        return fold(self).contains(fold(needle))
    }
}

enum GoToFolderChoice: Hashable {
    case suggestion(FolderSuggestion.Source)
    case typed(String)
}

/// Enums whose English raw value is also their display text. The raw value stays the
/// stored/report value; `localizedTitle` looks it up in Localizable.xcstrings for display.
protocol RawTitled: RawRepresentable where RawValue == String {}
extension RawTitled {
    var localizedTitle: String { Bundle.main.localizedString(forKey: rawValue, value: rawValue, table: nil) }
}
extension FileSearchScope: RawTitled {}
extension FileSearchKind: RawTitled {}
extension CompareEntryKind: RawTitled {}
extension RenameDateSource: RawTitled {}
extension DropAction: RawTitled {}
extension VerificationStatus: RawTitled {}
extension VerificationStage: RawTitled {}
extension TransferOperation: RawTitled {}
extension TransferStage: RawTitled {}
extension ConflictChoice: RawTitled {}
