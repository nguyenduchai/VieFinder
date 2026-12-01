import AppKit
import SwiftUI

/// AppKit supplies native multi-file dragging and responder-chain editing commands.
struct FileTableView: NSViewRepresentable {
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    var activate: () -> Void = {}
    var focusRequest = 0
    var isActive = true
    /// Optional columns, shared by every List view and the View menu.
    @AppStorage(ListColumn.storageKey) private var columnStorage = ListColumn.defaultStorage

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
        // Optional columns are added in updateNSView from the shared preference.
        let name = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Name"))
        name.title = Bundle.main.localizedString(forKey: "Name", value: "Name", table: nil)
        name.isEditable = false; name.width = 260; name.minWidth = 130
        name.resizingMask = [.autoresizingMask, .userResizingMask]
        table.addTableColumn(name)
        let headerMenu = NSMenu()
        headerMenu.delegate = context.coordinator
        context.coordinator.headerMenu = headerMenu
        table.headerView?.menu = headerMenu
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
        let storage = $columnStorage
        coordinator.storeColumns = { storage.wrappedValue = ListColumn.encode($0) }
        coordinator.enabledColumns = ListColumn.decode(columnStorage)
        // The iCloud column appears only where iCloud items are listed.
        let hasCloudItems = browser.visibleItems.contains { $0.cloudState != nil }
        let wanted = coordinator.enabledColumns.filter { $0 != .iCloud || hasCloudItems }
        let columnsChanged = coordinator.syncColumns(wanted)
        coordinator.fitColumns()
        if coordinator.items != browser.visibleItems || columnsChanged {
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
        var enabledColumns: [ListColumn] = ListColumn.defaults
        var storeColumns: ([ListColumn]) -> Void = { _ in }
        weak var headerMenu: NSMenu?

        /// Adds and removes optional columns so the table shows Name followed by
        /// `wanted` in their standard order. Returns whether anything changed.
        func syncColumns(_ wanted: [ListColumn]) -> Bool {
            guard let table else { return false }
            let current = table.tableColumns.dropFirst().compactMap { ListColumn(rawValue: $0.identifier.rawValue) }
            guard current != wanted else { return false }
            for column in table.tableColumns.dropFirst() { table.removeTableColumn(column) }
            for value in wanted {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(value.rawValue))
                column.title = value.title
                column.headerToolTip = value == .iCloud ? String(localized: "iCloud status") : nil
                column.isEditable = false
                column.width = value.preferredWidth; column.minWidth = value.minimumWidth
                column.resizingMask = [.autoresizingMask, .userResizingMask]
                table.addTableColumn(column)
            }
            return true
        }

        @objc func toggleColumn(_ sender: NSMenuItem) {
            guard let value = sender.representedObject as? String, let column = ListColumn(rawValue: value) else { return }
            var columns = enabledColumns
            if let index = columns.firstIndex(of: column) { columns.remove(at: index) } else { columns.append(column) }
            storeColumns(columns)
        }
        @objc func resetColumns(_ sender: Any?) { userSizedColumns = false; storeColumns(ListColumn.defaults) }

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
            var widths = others.map { ListColumn(rawValue: $0.identifier.rawValue).map { CGFloat($0.preferredWidth) } ?? $0.width }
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
            if identifier.rawValue == ListColumn.iCloud.rawValue {
                let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? CloudStatusCell) ?? CloudStatusCell(identifier: identifier, target: self)
                cell.show(item.cloudState)
                return cell
            }
            if identifier.rawValue == "Name" {
                let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? FileNameCell) ?? FileNameCell(identifier: identifier)
                let protected = operations.evidence.source(containing: item.url) != nil
                cell.textField?.stringValue = item.name
                cell.imageView?.image = FileIcons.icon(for: item, protected: protected)
                // Without an iCloud column, the status badge follows the name as in Finder.
                let showsColumn = tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(ListColumn.iCloud.rawValue)) != nil
                cell.showStatus(showsColumn ? nil : item.cloudState)
                cell.toolTip = protected ? String(localized: "EVIDENCE — READ ONLY") : (showsColumn ? nil : item.cloudState?.detail)
                return cell
            }
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView) ?? makeCell(identifier)
            func date(_ value: Date?) -> String { value?.formatted(date: .numeric, time: .shortened) ?? "—" }
            switch ListColumn(rawValue: identifier.rawValue) {
            case .size: cell.textField?.stringValue = item.formattedSize
            case .kind: cell.textField?.stringValue = item.kind
            case .created: cell.textField?.stringValue = date(item.creationDate)
            case .added: cell.textField?.stringValue = date(item.dateAdded)
            default: cell.textField?.stringValue = date(item.modificationDate)
            }
            return cell
        }

        @objc func cloudBadgeClicked(_ sender: NSButton) {
            guard let table else { return }
            let row = table.row(for: sender)
            guard items.indices.contains(row), items[row].cloudState?.canRequestDownload == true else { return }
            activate()
            let url = items[row].url
            Task { await browser.downloadItem(url) }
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
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 5),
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
            if menu === headerMenu {
                menu.removeAllItems()
                let title = menu.addItem(withTitle: String(localized: "Show Columns"), action: nil, keyEquivalent: "")
                title.isEnabled = false
                for column in ListColumn.allCases {
                    let item = menu.addItem(withTitle: column.title, action: #selector(toggleColumn(_:)), keyEquivalent: "")
                    item.target = self; item.representedObject = column.rawValue
                    item.state = enabledColumns.contains(column) ? .on : .off
                    if column == .iCloud { item.toolTip = String(localized: "Shown only in folders that contain iCloud items.") }
                }
                menu.addItem(.separator())
                let reset = menu.addItem(withTitle: String(localized: "Restore Default Columns"), action: #selector(resetColumns(_:)), keyEquivalent: "")
                reset.target = self
                return
            }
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

/// Name cell: the item's real icon, its name and, when no iCloud column is shown,
/// a trailing iCloud status badge.
@MainActor
final class FileNameCell: NSTableCellView {
    private let status = NSImageView()
    private var statusWidth: NSLayoutConstraint!

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let image = NSImageView(), label = NSTextField(labelWithString: "")
        image.imageScaling = .scaleProportionallyUpOrDown
        label.lineBreakMode = .byTruncatingTail; label.textColor = .labelColor
        for view in [image, label, status] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        imageView = image; textField = label
        statusWidth = status.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 20), image.heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            status.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 4),
            status.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            status.centerYAnchor.constraint(equalTo: centerYAnchor), statusWidth
        ])
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { nil }

    func showStatus(_ state: CloudFileState?) {
        status.image = state.flatMap { $0 == .availableLocally ? nil : FileIcons.cloudBadge($0) }
        statusWidth.constant = status.image == nil ? 0 : 16
        status.setAccessibilityLabel(state?.title)
    }
}

/// iCloud column: a status badge. A cloud-only item's badge downloads it when clicked.
@MainActor
final class CloudStatusCell: NSTableCellView {
    private let button = NSButton()

    init(identifier: NSUserInterfaceItemIdentifier, target: FileTableView.Coordinator) {
        super.init(frame: .zero)
        self.identifier = identifier
        button.isBordered = false; button.imagePosition = .imageOnly; button.title = ""
        button.target = target; button.action = #selector(FileTableView.Coordinator.cloudBadgeClicked(_:))
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: centerXAnchor), button.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 22), button.heightAnchor.constraint(equalToConstant: 20)
        ])
    }
    required init?(coder: NSCoder) { nil }

    func show(_ state: CloudFileState?) {
        button.image = state.flatMap { FileIcons.cloudBadge($0, pointSize: 14) }
        button.isEnabled = state != nil
        let download = state?.canRequestDownload == true
        button.toolTip = state.map { download ? $0.title + " — " + String(localized: "Click to download") : $0.detail }
        button.setAccessibilityLabel(state?.title)
        button.setAccessibilityIdentifier(download ? "downloadFromICloud" : "iCloudStatus")
    }
}
