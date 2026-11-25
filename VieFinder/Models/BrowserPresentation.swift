import Foundation

enum BrowserViewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case list, icons, columns, gallery
    var id: Self { self }
    var title: String {
        switch self { case .list: String(localized: "List"); case .icons: String(localized: "Icons"); case .columns: String(localized: "Columns"); case .gallery: String(localized: "Gallery") }
    }
    var symbol: String {
        switch self { case .list: "list.bullet"; case .icons: "square.grid.2x2"; case .columns: "rectangle.split.3x1"; case .gallery: "photo.on.rectangle" }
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

enum WorkspaceSearchMode: String, CaseIterable, Identifiable {
    case filenames = "Names & Metadata", indexedText = "Indexed Text & OCR"
    var id: Self { self }
}

enum WorkspaceDrawer: String, CaseIterable, Identifiable {
    case shelf = "File Shelf", transfers = "Transfer Queue", activity = "Activity"
    var id: Self { self }
}
