enum PaneLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case onePane, verticalSplit, horizontalSplit, quad

    var id: Self { self }
    var title: String {
        switch self {
        case .onePane: "One Pane"
        case .verticalSplit: "Vertical Split"
        case .horizontalSplit: "Horizontal Split"
        case .quad: "Quad Pane"
        }
    }
    var paneCount: Int {
        switch self {
        case .onePane: 1
        case .verticalSplit, .horizontalSplit: 2
        case .quad: 4
        }
    }
}
