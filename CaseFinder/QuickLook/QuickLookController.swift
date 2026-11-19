import AppKit
import QuickLookUI
import Observation

@MainActor
@objc protocol QuickLookActions {
    func toggleQuickLook(_ sender: Any?)
}

/// QLPreviewPanel is application-wide. Only the responder-chain owner supplies
/// its data; each browser window keeps its own selection and releases on close.
@MainActor
final class QuickLookController: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    private weak var model: WorkspaceViewModel?
    private weak var panel: QLPreviewPanel?
    private var urls: [URL] = []

    init(model: WorkspaceViewModel) { self.model = model }

    func begin(_ panel: QLPreviewPanel) {
        self.panel = panel
        panel.identifier = NSUserInterfaceItemIdentifier("quickLookPanel")
        panel.dataSource = self
        panel.delegate = self
        observeSelection()
    }

    func end(_ panel: QLPreviewPanel) {
        if panel.dataSource === self { panel.dataSource = nil }
        if panel.delegate === self { panel.delegate = nil }
        self.panel = nil
        urls = []
    }

    func close() {
        if let panel, panel.dataSource === self { panel.orderOut(nil) }
    }

    private func observeSelection() {
        guard let model, let panel, panel.dataSource === self else { return }
        withObservationTracking {
            let items = model.previewItems
            let usable = model.canPreview && !model.isClosed
            // If any selected item becomes nonlocal/unknown, dismiss the whole
            // request rather than silently previewing only its remaining items.
            let next = usable && items.allSatisfy(\.canReadContent) ? items.map(\.url) : []
            if next != urls {
                urls = next
                panel.reloadData()
                panel.currentPreviewItemIndex = 0
            }
            if next.isEmpty { panel.orderOut(nil) }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeSelection() }
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        if event.keyCode == 49 || event.keyCode == 53 { panel.orderOut(nil); return true }
        if [123, 124, 125, 126].contains(event.keyCode), let table = model?.nativeWindow?.firstResponder as? NSTableView {
            table.keyDown(with: event)
            return true
        }
        return false
    }
}
