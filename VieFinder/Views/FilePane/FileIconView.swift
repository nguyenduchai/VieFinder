import AppKit
import SwiftUI

/// Native, virtualized icon selection and file-URL dragging. All mutations still
/// pass through the same pane operation model as the list view.
struct FileIconView: NSViewRepresentable {
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    let activate: () -> Void
    var focusRequest = 0
    var isActive = true
    func makeCoordinator() -> Coordinator { Coordinator(browser: browser, operations: operations, activate: activate) }
    func makeNSView(context: Context) -> NSScrollView {
        let collection = FileIconCollection()
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 112, height: 102); layout.minimumInteritemSpacing = 8; layout.minimumLineSpacing = 8
        layout.sectionInset = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        collection.collectionViewLayout = layout
        collection.register(FileIconItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("fileIcon"))
        collection.isSelectable = true; collection.allowsMultipleSelection = true
        collection.dataSource = context.coordinator; collection.delegate = context.coordinator; collection.coordinator = context.coordinator
        collection.backgroundColors = [.textBackgroundColor]
        collection.setAccessibilityIdentifier("fileIcons")
        collection.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        collection.setDraggingSourceOperationMask(.copy, forLocal: false)
        collection.registerForDraggedTypes([.fileURL])
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.documentView = collection
        context.coordinator.collection = collection
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let collection = scroll.documentView as? FileIconCollection else { return }
        let model = context.coordinator; model.activate = activate
        if model.items != browser.visibleItems || model.evidence != operations.evidence.sources {
            model.items = browser.visibleItems; model.evidence = operations.evidence.sources
            model.clearDrop(); collection.reloadData()
        }
        collection.setDraggingSourceOperationMask(operations.selectedURLs.contains(where: operations.evidence.intersects) ? .copy : [.copy, .move], forLocal: true)
        model.syncing = true
        collection.selectionIndexPaths = Set(model.items.indices.filter { browser.selection.contains(model.items[$0].id) }.map { IndexPath(item: $0, section: 0) })
        model.syncing = false
        model.requestedFocus = focusRequest; model.active = isActive; model.focusIfRequested()
    }
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) { coordinator.clearDrop() }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
        let browser: FileBrowserViewModel
        let operations: FileOperationsViewModel
        var activate: () -> Void
        weak var collection: FileIconCollection?
        var items: [FileItem] = []
        var evidence: [EvidenceSource] = []
        var syncing = false
        var focus = 0
        var requestedFocus = 0
        var active = false
        private var plan: Plan?
        private var ready: DropAction?
        private var planTask: Task<Void, Never>?
        init(browser: FileBrowserViewModel, operations: FileOperationsViewModel, activate: @escaping () -> Void) {
            self.browser = browser; self.operations = operations; self.activate = activate
        }
        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { items.count }
        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let item = collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("fileIcon"), for: indexPath)
            if let icon = item as? FileIconItem, items.indices.contains(indexPath.item) {
                icon.configure(items[indexPath.item], protected: operations.evidence.source(containing: items[indexPath.item].url) != nil)
            }
            return item
        }
        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { selectionChanged() }
        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { selectionChanged() }
        func selectionChanged() {
            guard !syncing, let collection else { return }
            activate(); collection.window?.makeFirstResponder(collection)
            browser.selection = Set(collection.selectionIndexPaths.compactMap { items.indices.contains($0.item) ? items[$0.item].id : nil })
        }
        func focusIfRequested() {
            guard active, requestedFocus > 0, focus != requestedFocus, !operations.navigationLocked,
                  let collection, let window = collection.window, window.attachedSheet == nil else { return }
            if window.makeFirstResponder(collection) { focus = requestedFocus }
        }
        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool { operations.canTransfer }
        func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
            guard operations.canTransfer, items.indices.contains(indexPath.item) else { return nil }
            return items[indexPath.item].url as NSURL
        }
        func open() { let browser = browser; Task { await browser.open(browser.selection) } }
        func menu(at point: NSPoint) -> NSMenu {
            if let index = collection?.indexPathForItem(at: point), items.indices.contains(index.item), !browser.selection.contains(items[index.item].id) {
                browser.selection = [items[index.item].id]; collection?.selectionIndexPaths = [index]
            } else if collection?.indexPathForItem(at: point) == nil {
                browser.selection = []; collection?.selectionIndexPaths = []
            }
            let menu = NSMenu(); menu.autoenablesItems = false
            for (title, tag, enabled) in [
                (String(localized: "Open"), 0, operations.isAvailable && browser.selection.count == 1),
                (String(localized: "Quick Look"), 1, operations.isAvailable && !browser.selection.isEmpty),
                (String(localized: "Copy"), 2, operations.canTransfer && !browser.selection.isEmpty),
                (String(localized: "Cut"), 3, operations.canMoveTransfer), (String(localized: "Paste"), 4, operations.canPasteTransfer),
                (String(localized: "Rename…"), 5, operations.canRemoveSelection && browser.selection.count == 1),
                (String(localized: "Duplicate"), 6, operations.canDuplicateSelection), (String(localized: "Copy To…"), 7, operations.canTransfer && !browser.selection.isEmpty),
                (String(localized: "Move To…"), 8, operations.canMoveTransfer), (String(localized: "New Folder…"), 9, operations.canWriteCurrentFolder),
                (String(localized: "Move to Trash…"), 10, operations.canRemoveSelection), (String(localized: "Download from iCloud"), 11, browser.canDownloadSelection),
                (String(localized: "Copy as Evidence…"), 12, operations.canCopyAsEvidence), (String(localized: "Mark as Evidence Source"), 13, operations.canMarkEvidence)
            ] {
                let item = menu.addItem(withTitle: title, action: #selector(performMenu(_:)), keyEquivalent: "")
                item.tag = tag; item.target = self; item.isEnabled = enabled
            }
            return menu
        }
        @objc private func performMenu(_ sender: NSMenuItem) {
            switch sender.tag {
            case 0: open()
            case 1: NSApp.sendAction(#selector(QuickLookActions.toggleQuickLook(_:)), to: collection?.window?.windowController, from: collection)
            case 2: operations.copySelection(cut: false)
            case 3: operations.copySelection(cut: true)
            case 4: Task { await operations.paste() }
            case 5: operations.promptForName(rename: true)
            case 6: Task { await operations.duplicate() }
            case 7: Task { await operations.chooseDestination(move: false) }
            case 8: Task { await operations.chooseDestination(move: true) }
            case 9: operations.promptForName(rename: false)
            case 10: operations.confirmTrash()
            case 11: Task { await browser.downloadSelection() }
            case 12: Task { await operations.copyAsEvidence() }
            case 13: Task { await operations.markEvidenceSource() }
            default: break
            }
        }
        private func proposed(_ info: any NSDraggingInfo) -> Plan? {
            guard operations.canTransfer, let collection, let current = browser.currentURL,
                  let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return nil }
            let point = collection.convert(info.draggingLocation, from: nil)
            let index = collection.indexPathForItem(at: point)?.item
            let folder = index.flatMap { items.indices.contains($0) && items[$0].isBrowsableDirectory ? items[$0].url : nil } ?? current
            return Plan(sources: urls, destination: folder, copy: NSEvent.modifierFlags.contains(.option) || !info.draggingSourceOperationMask.contains(.move))
        }
        func draggingUpdated(_ info: any NSDraggingInfo) -> NSDragOperation {
            guard let value = proposed(info) else { clearDrop(); return [] }
            if plan == value, let ready { return ready == .copy ? .copy : .move }
            if plan != value {
                clearDrop(); plan = value; operations.dropPreview = String(localized: "Checking drop destination…")
                planTask = Task { [weak self] in
                    guard let self else { return }
                    do {
                        let action = try await operations.previewDrop(value.sources, to: value.destination, forceCopy: value.copy)
                        guard !Task.isCancelled, plan == value else { return }
                        ready = action; operations.dropPreview = String(localized: "\(action.localizedTitle) \(value.sources.count) items to \(value.destination.lastPathComponent)")
                    } catch { if !Task.isCancelled { operations.dropPreview = String(localized: "Cannot drop here: ") + error.localizedDescription } }
                }
            }
            return []
        }
        func performDrop(_ info: any NSDraggingInfo) -> Bool {
            guard let value = plan, value == proposed(info), let ready else { return false }
            activate(); clearDrop()
            Task { await operations.drop(value.sources, to: value.destination, action: ready) }
            return true
        }
        func clearDrop() { planTask?.cancel(); planTask = nil; plan = nil; ready = nil; operations.dropPreview = "" }
        private struct Plan: Equatable { let sources: [URL]; let destination: URL; let copy: Bool }
    }
}

@MainActor
final class FileIconCollection: NSCollectionView, NSUserInterfaceValidations {
    weak var coordinator: FileIconView.Coordinator?
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); coordinator?.focusIfRequested() }
    override func mouseDown(with event: NSEvent) {
        coordinator?.activate(); window?.makeFirstResponder(self); super.mouseDown(with: event)
        if event.clickCount == 2 { coordinator?.open() }
    }
    override func becomeFirstResponder() -> Bool { let value = super.becomeFirstResponder(); if value { coordinator?.activate() }; return value }
    override func menu(for event: NSEvent) -> NSMenu? {
        coordinator?.activate(); window?.makeFirstResponder(self)
        return coordinator?.menu(at: convert(event.locationInWindow, from: nil))
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            quickLookPreviewItems(self); return
        }
        super.keyDown(with: event)
    }
    override func quickLookPreviewItems(_ sender: Any?) {
        NSApp.sendAction(#selector(QuickLookActions.toggleQuickLook(_:)), to: window?.windowController, from: self)
    }
    @objc func copy(_ sender: Any?) { coordinator?.operations.copySelection(cut: false) }
    @objc func cut(_ sender: Any?) { coordinator?.operations.copySelection(cut: true) }
    @objc func paste(_ sender: Any?) { let model = coordinator?.operations; Task { await model?.paste() } }
    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        guard let model = coordinator?.operations else { return false }
        switch item.action {
        case #selector(copy(_:)): return model.canTransfer && !model.selectedURLs.isEmpty
        case #selector(cut(_:)): return model.canMoveTransfer
        case #selector(paste(_:)): return model.canPasteTransfer
        default: return false
        }
    }
    override func wantsPeriodicDraggingUpdates() -> Bool { true }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { coordinator?.draggingUpdated(sender) ?? [] }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { coordinator?.draggingUpdated(sender) ?? [] }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { !draggingUpdated(sender).isEmpty }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { coordinator?.performDrop(sender) ?? false }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { coordinator?.clearDrop() }
}

@MainActor
private final class FileIconItem: NSCollectionViewItem {
    override func loadView() {
        let image = NSImageView(); image.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(wrappingLabelWithString: ""); name.alignment = .center; name.maximumNumberOfLines = 2
        name.isSelectable = false; name.isEditable = false
        name.lineBreakMode = .byTruncatingMiddle; name.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let stack = FileIconSurface(views: [image, name]); stack.orientation = .vertical; stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 7, left: 5, bottom: 5, right: 5)
        image.heightAnchor.constraint(equalToConstant: 52).isActive = true
        image.widthAnchor.constraint(equalToConstant: 56).isActive = true
        view = stack; imageView = image; textField = name
    }
    override var isSelected: Bool { didSet { updateSelection() } }
    func configure(_ file: FileItem, protected: Bool) {
        // Finder shows a non-local iCloud status as a small badge before the name.
        let name = NSMutableAttributedString()
        if let state = file.cloudState, state != .availableLocally, let badge = FileIcons.cloudBadge(state, pointSize: 10) {
            let attachment = NSTextAttachment(); attachment.image = badge
            name.append(NSAttributedString(attachment: attachment)); name.append(NSAttributedString(string: " "))
        }
        name.append(NSAttributedString(string: file.name, attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingMiddle
        name.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: name.length))
        textField?.attributedStringValue = name
        imageView?.image = FileIcons.icon(for: file, protected: protected)
        imageView?.contentTintColor = nil
        let status = file.cloudState.map { " — " + $0.title } ?? ""
        view.setAccessibilityLabel(file.name); view.toolTip = file.url.path + status + (protected ? String(localized: " — EVIDENCE — READ ONLY") : "")
        updateSelection()
    }
    private func updateSelection() {
        (view as? FileIconSurface)?.selected = isSelected
    }
}

@MainActor
private final class FileIconSurface: NSStackView {
    var selected = false { didSet { needsDisplay = true } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) {
        var ancestor = superview
        while let view = ancestor {
            if let collection = view as? FileIconCollection { collection.mouseDown(with: event); return }
            ancestor = view.superview
        }
        super.mouseDown(with: event)
    }
    override func rightMouseDown(with event: NSEvent) {
        var ancestor = superview
        while let view = ancestor {
            if let collection = view as? FileIconCollection { collection.rightMouseDown(with: event); return }
            ancestor = view.superview
        }
        super.rightMouseDown(with: event)
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if selected {
            NSColor.selectedContentBackgroundColor.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
    }
}
