import AppKit
import Observation
import SwiftUI
import QuickLookUI

/// SwiftUI owns the application and Settings; public AppKit windows host SwiftUI
/// content so close safety and deterministic multi-window restoration share one owner.
@MainActor
@Observable
final class WindowCoordinator {
    let library: WorkspaceLibrary
    private let logging: MainWindowViewModel
    private let inactiveModel: WorkspaceViewModel
    private var controllers: [UUID: BrowserWindowController] = [:]
    private var activityWindow: NSWindow?
    private(set) var activeModel: WorkspaceViewModel?
    private var started = false
    var commandModel: WorkspaceViewModel { activeModel ?? controllers.values.first?.model ?? inactiveModel }
    var canOpenWindow: Bool { library.isReady && !library.isTerminating && !library.hasPendingInteraction }

    init(library: WorkspaceLibrary = WorkspaceLibrary(), logging: MainWindowViewModel) {
        self.library = library; self.logging = logging
        inactiveModel = WorkspaceViewModel(library: library, window: library.windows[0])
        library.showWindow = { [weak self] id in self?.show(id) }
        library.openWorkspaceWindow = { [weak self] id in self?.openWorkspace(id) }
        library.retryLoadWindows = { [weak self] in await self?.reloadWindows() }
        observeAppearance()
    }

    private func observeAppearance() {
        withObservationTracking {
            let name: NSAppearance.Name? = switch library.settings.appearance {
            case .system: nil
            case .light: .aqua
            case .dark: .darkAqua
            }
            NSApplication.shared.appearance = name.flatMap { NSAppearance(named: $0) }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeAppearance() }
        }
    }

    func start() async {
        guard !started else { return }
        started = true
        await library.start()
        let restoredActive = library.activeWindowID
        for record in library.windows { await present(record) }
        if let restoredActive { show(restoredActive) }
    }

    func newWindow() {
        guard let record = library.makeWindow() else { return }
        Task { await present(record) }
    }

    private func reloadWindows() async {
        guard !library.isReady, !library.isRestoring else { return }
        await library.start()
        guard library.isReady else { return }
        // The failed-load placeholder has no document state. Replace it only
        // after successful validation, restoring every window in the archive.
        activeModel = nil
        library.discardPresentationModels()
        for controller in controllers.values {
            controller.model.isClosed = true
            controller.window?.delegate = nil
            controller.window?.close()
        }
        controllers.removeAll()
        let active = library.activeWindowID
        for record in library.windows { await present(record) }
        if let active { show(active) }
    }

    func openWorkspace(_ id: UUID) {
        if let owner = library.owner(of: id) { show(owner.id); return }
        guard let record = library.makeWindow(workspaceID: id) else { return }
        Task { await present(record) }
    }

    func showMainWindow() {
        if let id = library.activeWindowID, controllers[id] != nil { show(id) }
        else if let id = controllers.keys.first { show(id) }
        else { newWindow() }
    }

    private func present(_ record: SavedWindow) async {
        guard controllers[record.id] == nil else { show(record.id); return }
        let model = WorkspaceViewModel(library: library, window: record)
        let controller = BrowserWindowController(model: model, logging: logging, coordinator: self)
        model.showActivityLog = { [weak self] in self?.showActivityLog() }
        controllers[record.id] = controller
        await model.start()
        controller.prepareInitialFocus()
        controller.restoreFrame(record.frame)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    func show(_ id: UUID) {
        controllers[id]?.showWindow(nil)
        controllers[id]?.window?.deminiaturize(nil)
        controllers[id]?.window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    /// Opens (or brings forward) the single Activity Log window.
    func showActivityLog() {
        if let activityWindow {
            activityWindow.makeKeyAndOrderFront(nil); NSApplication.shared.activate(); return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        let view = ActivityLogView(library: library, undo: { [weak self] entry in self?.reviewUndo(entry) },
            canUndo: { [weak self] entry in self?.library.activity.canUndo(entry) ?? false },
            window: { [weak window] in window },
            openSettings: { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) })
            .preferredColorScheme(BrowserWindowController.testColorScheme)
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.minSize]
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 1180, height: 680))
        window.title = String(localized: "Activity Log")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.identifier = NSUserInterfaceItemIdentifier("activityLogWindow")
        window.tabbingMode = .disallowed
        window.setFrameAutosaveName("VieFinderActivityLog")
        if !window.setFrameUsingName("VieFinderActivityLog") { window.center() }
        activityWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    /// Undo from the Activity Log happens in the window that shows the entry's Workspace.
    private func reviewUndo(_ entry: ActivityEntry) {
        guard let owner = library.owner(of: entry.workspaceID), let model = controllers[owner.id]?.model else {
            NSSound.beep(); return
        }
        show(owner.id)
        Task { await model.reviewUndo(entry) }
    }

    func becameKey(_ model: WorkspaceViewModel) { activeModel = model; library.focus(model.id) }
    func resignedKey(_ model: WorkspaceViewModel) { if activeModel === model { activeModel = nil } }

    func shouldClose(_ model: WorkspaceViewModel) -> Bool {
        guard !library.isTerminating else { return false }
        guard model.canClose else {
            // Keep the existing operation/status or sheet visible. Introducing
            // another sheet here could compete with a later file conflict.
            NSSound.beep()
            return false
        }
        if controllers.count == 1 {
            // Retain the final window's session and await its writer, as on Quit.
            NSApplication.shared.terminate(nil)
            return false
        }
        return true
    }

    func didClose(_ model: WorkspaceViewModel) {
        guard !library.isTerminating else { return }
        library.closeWindow(model.id)
        if activeModel === model { activeModel = nil }
        controllers[model.id] = nil
    }
}

@MainActor
private final class BrowserWindowController: NSWindowController, NSWindowDelegate, QuickLookActions {
    let model: WorkspaceViewModel
    private weak var coordinator: WindowCoordinator?
    private let quickLook: QuickLookController
    private var restoringFrame = false
    private var initialFocus: FilePaneViewModel?

    init(model: WorkspaceViewModel, logging: MainWindowViewModel, coordinator: WindowCoordinator) {
        self.model = model; self.coordinator = coordinator
        quickLook = QuickLookController(model: model)
        let content = MainWindow(viewModel: logging, workspaces: model).preferredColorScheme(Self.testColorScheme)
        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 1000, height: 600))
        window.isReleasedWhenClosed = false
        window.isRestorable = false // The validated local archive is the only session restorer.
        window.identifier = NSUserInterfaceItemIdentifier("workspaceWindow-\(model.id)")
        window.tabbingMode = .disallowed
        super.init(window: window)
        model.nativeWindow = window
        model.quickLookAction = { [weak self] in self?.toggleQuickLook(nil) }
        window.delegate = self
        window.center()
        observePresentation()
    }

    required init?(coder: NSCoder) { nil }

    func prepareInitialFocus() { initialFocus = model.panes.activePane }

    func restoreFrame(_ saved: WindowFrame?) {
        restoringFrame = true
        if let frame = saved?.constrained(to: NSScreen.screens.map(\.visibleFrame), minimum: window?.minSize ?? CGSize(width: 800, height: 420)) {
            window?.setFrame(frame, display: false)
        } else if let other = coordinator?.commandModel.nativeWindow, other !== window {
            window?.cascadeTopLeft(from: CGPoint(x: other.frame.minX + 24, y: other.frame.maxY - 24))
        }
        restoringFrame = false
        saveFrame()
    }

    private func observePresentation() {
        withObservationTracking {
            let workspace = model.activeWorkspace
            let folder = model.panes.activePane.browser.currentURL?.lastPathComponent
            window?.title = workspace.hasDefaultName ? folder ?? AppIdentity.displayName : String(localized: "\(workspace.name) — \(folder ?? AppIdentity.displayName)")
            if let window, window.contentMinSize != model.minimumContentSize {
                window.contentMinSize = model.minimumContentSize
                // Growing content must not place controls under the Dock or off
                // the display. Keep the native window inside its working area.
                if !window.styleMask.contains(.fullScreen),
                   let fitted = WindowFrame(window.frame).constrained(to: NSScreen.screens.map(\.visibleFrame), minimum: window.minSize),
                   fitted != window.frame {
                    window.setFrame(fitted, display: true)
                }
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observePresentation() }
        }
    }

    private func saveFrame() {
        if !restoringFrame, let window { model.library.updateFrame(window.frame, for: model.id) }
    }
    @objc func toggleQuickLook(_ sender: Any?) {
        guard model.canPreview else { return }
        guard model.previewItems.allSatisfy(\.canReadContent) else {
            model.panes.activePane.browser.failure = BrowserFailure(title: String(localized: "Quick Look needs confirmed local availability"), reason: String(localized: "Wait for iCloud status to update, or use Download from iCloud, then preview again when every selected item is available locally."), url: nil)
            return
        }
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible, panel.currentController as AnyObject? === self { panel.orderOut(nil); return }
        // Presenting the initially hidden panel lets AppKit establish control.
        // Its data source/delegate are assigned only from the begin callback.
        panel.makeKeyAndOrderFront(nil)
    }

    // QuickLookUI's legacy NSObject hooks lack actor annotations. AppKit invokes
    // these UI callbacks on the main thread; assert that boundary explicitly.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { MainActor.assumeIsolated { model.canPreview } }
    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { quickLook.begin(panel) } }
    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { MainActor.assumeIsolated { quickLook.end(panel) } }

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidResize(_ notification: Notification) { saveFrame() }
    func windowDidBecomeKey(_ notification: Notification) {
        coordinator?.becameKey(model)
        if QLPreviewPanel.sharedPreviewPanelExists() { QLPreviewPanel.shared()?.updateController() }
        if let pane = initialFocus {
            initialFocus = nil
            model.panes.activate(pane, focus: true)
        }
    }
    func windowDidResignKey(_ notification: Notification) { coordinator?.resignedKey(model) }
    func windowShouldClose(_ sender: NSWindow) -> Bool { coordinator?.shouldClose(model) ?? false }
    func windowWillClose(_ notification: Notification) {
        quickLook.close()
        coordinator?.didClose(model)
    }

    static var testColorScheme: ColorScheme? {
        #if DEBUG
        switch ProcessInfo.processInfo.environment["CASEFINDER_UI_TEST_APPEARANCE"] {
        case "light": .light
        case "dark": .dark
        default: nil
        }
        #else
        nil
        #endif
    }
}
