import Foundation

enum FavoriteLocation: String, CaseIterable, Identifiable, Sendable {
    case desktop = "Desktop"
    case documents = "Documents"
    case downloads = "Downloads"

    var id: Self { self }
    var title: String {
        switch self {
        case .desktop: String(localized: "Desktop")
        case .documents: String(localized: "Documents")
        case .downloads: String(localized: "Downloads")
        }
    }
    var symbol: String {
        switch self {
        case .desktop: "desktopcomputer"
        case .documents: "doc"
        case .downloads: "arrow.down.circle"
        }
    }
}
