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

/// Optional columns of the List view. Raw values are table identifiers, catalog keys
/// and the stored preference; the Name column is always shown.
enum ListColumn: String, CaseIterable, Identifiable, Sendable {
    case size = "Size", kind = "Kind", modified = "Date Modified", created = "Date Created", added = "Date Added", iCloud = "iCloud"
    var id: Self { self }
    var title: String { self == .iCloud ? "iCloud" : Bundle.main.localizedString(forKey: rawValue, value: rawValue, table: nil) }
    var preferredWidth: Double {
        switch self { case .size: 74; case .kind: 112; case .modified, .created, .added: 134; case .iCloud: 52 }
    }
    var minimumWidth: Double {
        switch self { case .size: 54; case .kind: 64; case .modified, .created, .added: 96; case .iCloud: 40 }
    }
    static let storageKey = "browser.listColumns"
    static let defaults: [ListColumn] = [.size, .kind, .modified, .iCloud]
    static let defaultStorage = defaults.map(\.rawValue).joined(separator: ",")
    /// The stored preference, in display order. Unknown names are ignored.
    static func decode(_ stored: String) -> [ListColumn] {
        let names = Set(stored.split(separator: ",").map(String.init))
        return allCases.filter { names.contains($0.rawValue) }
    }
    static func encode(_ columns: [ListColumn]) -> String {
        allCases.filter(columns.contains).map(\.rawValue).joined(separator: ",")
    }
}

enum WorkspaceDrawer: String, CaseIterable, Identifiable {
    case shelf = "File Shelf", transfers = "Transfer Queue", activity = "Activity"
    var id: Self { self }
}
