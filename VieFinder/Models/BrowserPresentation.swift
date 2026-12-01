import Foundation

enum BrowserViewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case list, icons, columns
    var id: Self { self }
    var title: String {
        switch self { case .list: String(localized: "List"); case .icons: String(localized: "Icons"); case .columns: String(localized: "Columns") }
    }
    var symbol: String {
        switch self { case .list: "list.bullet"; case .icons: "square.grid.2x2"; case .columns: "rectangle.split.3x1" }
    }
    /// Views saved by earlier versions (such as the removed Gallery) open as List.
    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .list
    }
}

struct SavedBrowserTab: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var url: URL?
    var backHistory: [URL] = []
    var forwardHistory: [URL] = []
    var viewMode: BrowserViewMode = .list
    // Missing in older v4 records means the original hidden-file behavior.
    var showHiddenFiles: Bool?
    var browserState: SavedPane { SavedPane(url: url, backHistory: backHistory, forwardHistory: forwardHistory) }
    var hasValidURLs: Bool {
        (backHistory + forwardHistory + (url.map { [$0] } ?? [])).allSatisfy {
            $0.isFileURL && $0.path.hasPrefix("/") && !$0.path.utf8.contains(0)
        }
    }
}

enum WorkspaceDrawer: String, CaseIterable, Identifiable {
    case shelf = "File Shelf", transfers = "Transfer Queue", activity = "Activity"
    var id: Self { self }
}
