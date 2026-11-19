import Foundation

enum WorkspaceCommand: String, CaseIterable, Identifiable {
    case openFolder, back, forward, up, refresh, newTab, closeTab, zoom
    case onePane, sideBySide, stacked, quad, inspector, shelf, collect, copyShelf, moveShelf
    case centralSearch, filenameSearch, ocr, pdf, archives, compare, duplicates, batchRename, newWorkspace, renameWorkspace
    var id: Self { self }
    var title: String {
        switch self {
        case .openFolder: "Open Folder…"; case .back: "Back"; case .forward: "Forward"; case .up: "Enclosing Folder"; case .refresh: "Refresh Folder"
        case .newTab: "New Pane Tab"; case .closeTab: "Close Pane Tab"; case .zoom: "Zoom / Restore Active Pane"
        case .onePane: "One Pane"; case .sideBySide: "Vertical Split"; case .stacked: "Horizontal Split"; case .quad: "Quad Pane"
        case .inspector: "Show / Hide Inspector"; case .shelf: "Show File Shelf"; case .collect: "Add Selection to File Shelf"
        case .copyShelf: "Copy Shelf Items to Active Pane…"; case .moveShelf: "Move Shelf Items to Active Pane…"
        case .centralSearch: "Workspace Search"; case .filenameSearch: "Advanced Filename Search…"
        case .ocr: "OCR & Indexed Text…"; case .pdf: "PDF Tools…"; case .archives: "Archive Browser & ZIP…"
        case .compare: "Compare Folders…"; case .duplicates: "Duplicate Finder…"; case .batchRename: "Batch Rename…"
        case .newWorkspace: "New Workspace…"; case .renameWorkspace: "Rename Workspace…"
        }
    }
    var symbol: String {
        switch self {
        case .openFolder, .up, .newWorkspace, .renameWorkspace: "folder"
        case .back: "chevron.left"; case .forward: "chevron.right"; case .refresh: "arrow.clockwise"
        case .newTab, .closeTab: "rectangle.stack"; case .zoom: "arrow.up.left.and.arrow.down.right"
        case .onePane: "rectangle"; case .sideBySide: "rectangle.split.2x1"; case .stacked: "rectangle.split.1x2"; case .quad: "square.grid.2x2"
        case .inspector: "sidebar.right"; case .shelf, .collect: "tray.full"; case .copyShelf, .moveShelf: "arrow.right.doc.on.clipboard"
        case .centralSearch, .filenameSearch: "magnifyingglass"; case .ocr: "text.viewfinder"; case .pdf: "doc.richtext"
        case .archives: "archivebox"; case .compare: "rectangle.split.2x1"; case .duplicates: "doc.on.doc"; case .batchRename: "pencil"
        }
    }
}
