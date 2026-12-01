enum PaneLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case onePane, verticalSplit, horizontalSplit

    var id: Self { self }
    var title: String {
        switch self {
        case .onePane: String(localized: "One Pane")
        case .verticalSplit: String(localized: "Vertical Split")
        case .horizontalSplit: String(localized: "Horizontal Split")
        }
    }
    var paneCount: Int {
        switch self {
        case .onePane: 1
        case .verticalSplit, .horizontalSplit: 2
        }
    }
    /// Layouts saved by earlier versions (such as the removed four-pane layout) open as Vertical Split.
    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .verticalSplit
    }
}
