import AppKit
import SwiftUI

/// AppKit supplies native multi-file dragging and responder-chain editing commands.
struct FileTableView: NSViewRepresentable {
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    var activate: () -> Void = {}
    var focusRequest = 0
    var isActive = true

    func makeCoordinator() -> Coordinator { Coordinator(browser: browser, operations: operations, activate: activate) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = FileOperationTable()
        table.coordinator = context.coordinator
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.allowsMultipleSelection = true
        table.rowHeight = 28
        table.usesAlternatingRowBackgroundColors = true
        table.style = .fullWidth
        table.setAccessibilityIdentifier("fileTable")
        // The coordinator fits columns to the pane: metadata columns keep compact widths,
        // Name takes the rest, and metadata shrinks toward its minimum before scrolling.
        for (name, width, minimum) in [("Name", 260.0, 130.0), ("Size", 78.0, 54.0), ("Kind", 124.0, 64.0), ("Date Modified", 142.0, 96.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(name))
            column.title = Bundle.main.localizedString(forKey: name, value: name, table: nil)
            column.isEditable = false
            column.width = width
            column.minWidth = minimum
            column.resizingMask = [.autoresizingMask, .userResizingMask]
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.openSelection(_:))
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        scroll.contentView.postsFrameChangedNotifications = true
        context.coordinator.table = table
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.clipViewDidResize(_:)),
                                               name: NSView.frameDidChangeNotification, object: scroll.contentView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? FileOperationTable else { return }
        let coordinator = context.coordinator
        coordinator.activate = activate
        table.setDraggingSourceOperationMask(operations.selectedURLs.contains(where: operations.evidence.intersects) ? .copy : [.copy, .move], forLocal: true)
        if coordinator.evidenceSources != operations.evidence.sources {
            coordinator.evidenceSources = operations.evidence.sources
            coordinator.clearDrop(); table.reloadData()
        }
        let hasCloudItems = browser.visibleItems.contains { $0.cloudState != nil }
        let cloudColumn = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("iCloud"))
        if hasCloudItems, cloudColumn == nil {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("iCloud"))
            column.title = "iCloud"; column.width = 136; column.minWidth = 80
            column.resizingMask = [.autoresizingMask, .userResizingMask]
            table.addTableColumn(column)
        } else if !hasCloudItems, let cloudColumn { table.removeTableColumn(cloudColumn) }
        coordinator.fitColumns()
        if coordinator.items != browser.visibleItems {
            coordinator.items = browser.visibleItems
            table.reloadData()
        }
        coordinator.syncingSelection = true
        let rows = IndexSet(coordinator.items.indices.filter { browser.selection.contains(coordinator.items[$0].id) })
        if table.selectedRowIndexes != rows { table.selectRowIndexes(rows, byExtendingSelection: false) }
        coordinator.syncingSelection = false
        coordinator.requestedFocus = focusRequest
        coordinator.isActive = isActive
        coordinator.focusIfRequested()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        let browser: FileBrowserViewModel
        let operations: FileOperationsViewModel
        weak var table: FileOperationTable?
        var items: [FileItem] = []
        var evidenceSources: [EvidenceSource] = []
        var syncingSelection = false
        var activate: () -> Void
        var handledFocusRequest = 0
        var requestedFocus = 0
        var isActive = false
        private var pendingPlan: DropPlanKey?
        private var readyPlan: (DropPlanKey, DropAction)?
        private var planTask: Task<Void, Never>?
        private var userSizedColumns = false
        private var fittingColumns = false
        private static let preferredWidths: [String: CGFloat] = ["Size": 74, "Kind": 112, "Date Modified": 134, "iCloud": 126]

        @objc func clipViewDidResize(_ notification: Notification) { fitColumns() }

        /// Name receives every point the metadata columns do not need. When the pane is
        /// narrow, metadata columns shrink proportionally to their minimum widths first.
        /// A column the user resizes by hand stops automatic fitting for this table.
        func fitColumns() {
            guard !userSizedColumns, !fittingColumns, let table, let clip = table.enclosingScrollView?.contentView,
                  let name = table.tableColumns.first(where: { $0.identifier.rawValue == "Name" }) else { return }
            fittingColumns = true; defer { fittingColumns = false }
            let others = table.tableColumns.filter { $0 !== name }
            let available = clip.bounds.width - table.intercellSpacing.width * CGFloat(table.tableColumns.count)
            var widths = others.map { Self.preferredWidths[$0.identifier.rawValue] ?? $0.width }
            let deficit = name.minWidth + widths.reduce(0, +) - available
            if deficit > 0 {
                let slack = zip(widths, others).map { max(0, $0 - $1.minWidth) }
                let total = slack.reduce(0, +)
                if total > 0 {
                    let ratio = min(1, deficit / total)
                    widths = zip(widths, slack).map { $0 - $1 * ratio }
                }
            }
            for (column, width) in zip(others, widths) where abs(column.width - width) > 0.5 { column.width = width }
            let nameWidth = max(name.minWidth, available - widths.reduce(0, +))
            if abs(name.width - nameWidth) > 0.5 { name.width = nameWidth }
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard !fittingColumns, let table, (table.headerView?.resizedColumn ?? -1) >= 0 else { return }
            userSizedColumns = true
        }

        init(browser: FileBrowserViewModel, operations: FileOperationsViewModel, activate: @escaping () -> Void) {
            self.browser = browser; self.operations = operations
            self.activate = activate
        }

        func focusIfRequested() {
            guard isActive, requestedFocus > 0, handledFocusRequest != requestedFocus,
                  !operations.navigationLocked, let table, let window = table.window,
                  window.attachedSheet == nil else { return }
            if window.makeFirstResponder(table) { handledFocusRequest = requestedFocus }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard items.indices.contains(row), let tableColumn else { return nil }
            let item = items[row]
            let identifier = tableColumn.identifier
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView) ?? makeCell(identifier)
            switch identifier.rawValue {
            case "Name":
                cell.textField?.stringValue = item.name
                let protected = operations.evidence.source(containing: item.url) != nil
                cell.imageView?.image = NSImage(systemSymbolName: protected ? "lock.fill" : item.isBrowsableDirectory ? "folder" : "doc", accessibilityDescription: protected ? String(localized: "EVIDENCE — READ ONLY") : nil)
                cell.toolTip = protected ? String(localized: "EVIDENCE — READ ONLY") : nil
            case "Size": cell.textField?.stringValue = item.formattedSize
            case "iCloud":
                cell.textField?.stringValue = item.cloudState?.title ?? "—"
                cell.toolTip = item.cloudState?.detail
            case "Kind": cell.textField?.stringValue = item.kind
            default: cell.textField?.stringValue = item.modificationDate?.formatted(date: .numeric, time: .shortened) ?? "—"
            }
            return cell
        }

        private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = identifier
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            label.textColor = .labelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            var leading = cell.leadingAnchor
            var inset: CGFloat = 5
            if identifier.rawValue == "Name" {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(image)
                cell.imageView = image
                NSLayoutConstraint.activate([
                    image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 5),
                    image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    image.widthAnchor.constraint(equalToConstant: 18), image.heightAnchor.constraint(equalToConstant: 18)
                ])
                leading = image.trailingAnchor
                inset = 6
            }
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leading, constant: inset),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -5),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !syncingSelection, let table else { return }
            browser.selection = Set(table.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].id : nil })
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !operations.navigationLocked && !browser.isLoading }

        @objc func openSelection(_ sender: Any?) {
            let row = table?.clickedRow ?? -1
            let ids: Set<URL> = items.indices.contains(row) ? [items[row].id] : browser.selection
            Task { await browser.open(ids) }
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let table else { return }
            let clicked = table.clickedRow
            if items.indices.contains(clicked), !table.selectedRowIndexes.contains(clicked) {
                table.selectRowIndexes(IndexSet(integer: clicked), byExtendingSelection: false)
            } else if clicked < 0 { table.deselectAll(nil) }
            menu.removeAllItems()
            let actions: [(String, Selector, Bool)] = [
                (String(localized: "Open"), #selector(openSelection(_:)), operations.isAvailable && browser.selection.count == 1),
                (String(localized: "Quick Look"), #selector(quickLookSelection(_:)), operations.isAvailable && !browser.selection.isEmpty),
                (String(localized: "Download from iCloud"), #selector(downloadSelection(_:)), browser.canDownloadSelection),
                (String(localized: "Copy"), #selector(FileOperationTable.copy(_:)), operations.canTransfer && !browser.selection.isEmpty),
                (String(localized: "Cut"), #selector(FileOperationTable.cut(_:)), operations.canMoveTransfer),
                (String(localized: "Paste"), #selector(FileOperationTable.paste(_:)), operations.canPasteTransfer),
                (String(localized: "Rename…"), #selector(renameSelection(_:)), browser.selection.count == 1 && operations.canRemoveSelection),
                (String(localized: "Duplicate"), #selector(duplicateSelection(_:)), operations.canDuplicateSelection),
                (String(localized: "Copy To…"), #selector(copyTo(_:)), operations.canTransfer && !browser.selection.isEmpty),
                (String(localized: "Move To…"), #selector(moveTo(_:)), operations.canMoveTransfer),
                (String(localized: "New Folder…"), #selector(newFolder(_:)), operations.canWriteCurrentFolder),
                (String(localized: "Move to Trash…"), #selector(trashSelection(_:)), operations.canRemoveSelection),
                (String(localized: "Mark as Evidence Source"), #selector(markEvidence(_:)), operations.canMarkEvidence),
                (String(localized: "Copy as Evidence…"), #selector(copyAsEvidence(_:)), operations.canCopyAsEvidence)
            ]
            menu.autoenablesItems = false
            for (title, action, enabled) in actions {
                let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
                item.target = [#selector(FileOperationTable.copy(_:)), #selector(FileOperationTable.cut(_:)), #selector(FileOperationTable.paste(_:))].contains(action) ? table : self
                item.isEnabled = enabled
            }
        }

        @objc func quickLookSelection(_ sender: Any?) {
            NSApp.sendAction(#selector(QuickLookActions.toggleQuickLook(_:)), to: nil, from: table)
        }
        @objc func downloadSelection(_ sender: Any?) { Task { await browser.downloadSelection() } }
        @objc func renameSelection(_ sender: Any?) { operations.promptForName(rename: true) }
        @objc func newFolder(_ sender: Any?) { operations.promptForName(rename: false) }
        @objc func duplicateSelection(_ sender: Any?) { Task { await operations.duplicate() } }
        @objc func copyTo(_ sender: Any?) { Task { await operations.chooseDestination(move: false) } }
        @objc func moveTo(_ sender: Any?) { Task { await operations.chooseDestination(move: true) } }
        @objc func markEvidence(_ sender: Any?) { Task { await operations.markEvidenceSource() } }
        @objc func copyAsEvidence(_ sender: Any?) { Task { await operations.copyAsEvidence() } }
        @objc func trashSelection(_ sender: Any?) { operations.confirmTrash() }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard operations.canTransfer, items.indices.contains(row) else { return nil }
            return items[row].url as NSURL
        }

        func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
            guard operations.canTransfer, let current = browser.currentURL else { return [] }
            let destination: URL
            let hitRow = tableView.row(at: tableView.convert(info.draggingLocation, from: nil))
            if items.indices.contains(hitRow), items[hitRow].isBrowsableDirectory {
                destination = items[hitRow].url
                tableView.setDropRow(hitRow, dropOperation: .on)
            }
            else { destination = current; tableView.setDropRow(-1, dropOperation: .on) }
            let urls = Self.fileURLs(info.draggingPasteboard)
            guard !urls.isEmpty else { return [] }
            let key = DropPlanKey(urls: urls, destination: destination, forceCopy: NSEvent.modifierFlags.contains(.option) || !info.draggingSourceOperationMask.contains(.move))
            if let (ready, action) = readyPlan, ready == key { return action == .copy ? .copy : .move }
            if pendingPlan != key {
                planTask?.cancel()
                pendingPlan = key
                readyPlan = nil
                operations.dropPreview = String(localized: "Checking drop destination…")
                planTask = Task { [weak self] in
                    guard let self else { return }
                    do {
                        let action = try await operations.previewDrop(urls, to: destination, forceCopy: key.forceCopy)
                        guard !Task.isCancelled, pendingPlan == key else { return }
                        readyPlan = (key, action)
                        operations.dropPreview = String(localized: "\(action.localizedTitle) \(urls.count) items to \(destination.lastPathComponent)")
                    } catch {
                        if !Task.isCancelled { operations.dropPreview = String(localized: "Cannot drop here: \(error.localizedDescription)") }
                    }
                }
            }
            return []
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            guard operations.canTransfer, let (key, action) = readyPlan,
                  key.urls == Self.fileURLs(info.draggingPasteboard) else { return false }
            let destination = dropOperation == .on && items.indices.contains(row) && items[row].isBrowsableDirectory ? items[row].url : browser.currentURL
            guard destination == key.destination else { return false }
            activate()
            tableView.window?.makeFirstResponder(tableView)
            clearDrop()
            Task { await operations.drop(key.urls, to: key.destination, action: action) }
            return true
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            clearDrop()
            // Local drops refresh through the operation model. Outgoing drags
            // advertise Copy only; the source never deletes or races a refresh.
        }

        func clearDrop() { planTask?.cancel(); pendingPlan = nil; readyPlan = nil; operations.dropPreview = "" }

        private static func fileURLs(_ pasteboard: NSPasteboard) -> [URL] {
            (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        }

        private struct DropPlanKey: Equatable {
            let urls: [URL]
            let destination: URL
            let forceCopy: Bool
        }
    }
}

@MainActor
final class FileOperationTable: NSTableView {
    weak var coordinator: FileTableView.Coordinator?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        coordinator?.focusIfRequested()
    }

    override func mouseDown(with event: NSEvent) {
        coordinator?.activate()
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        coordinator?.activate()
        window?.makeFirstResponder(self)
        super.rightMouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { coordinator?.activate() }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]).isEmpty {
            NSApp.sendAction(#selector(QuickLookActions.toggleQuickLook(_:)), to: nil, from: self)
            return
        }
        super.keyDown(with: event)
    }

    @objc func copy(_ sender: Any?) { coordinator?.operations.copySelection(cut: false) }
    @objc func cut(_ sender: Any?) { coordinator?.operations.copySelection(cut: true) }
    @objc func paste(_ sender: Any?) { Task { await coordinator?.operations.paste() } }

    // Revalidate a stationary hover after the actor finishes planning the drop.
    override func wantsPeriodicDraggingUpdates() -> Bool { true }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // NSTableView caches its data-source result until the proposed row changes.
        // Keep native autoscroll, but recheck our asynchronously prepared plan on
        // periodic updates even when the pointer stays over the same folder.
        _ = super.draggingUpdated(sender)
        let row = row(at: convert(sender.draggingLocation, from: nil))
        return coordinator?.tableView(self, validateDrop: sender, proposedRow: row, proposedDropOperation: .on) ?? []
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        !draggingUpdated(sender).isEmpty
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let row = row(at: convert(sender.draggingLocation, from: nil))
        let accepted = coordinator?.tableView(self, acceptDrop: sender, row: row, dropOperation: .on) ?? false
        setDropRow(-1, dropOperation: .above)
        return accepted
    }


    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        guard let coordinator, coordinator.operations.canTransfer else { return false }
        switch item.action {
        case #selector(copy(_:)): return !coordinator.browser.selection.isEmpty
        case #selector(cut(_:)): return coordinator.operations.canMoveTransfer
        case #selector(paste(_:)): return coordinator.operations.canPasteTransfer
        default: return super.validateUserInterfaceItem(item)
        }
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        coordinator?.clearDrop()
    }
}
