import AppKit

/// Normal Quit protects every window and awaits the one application-wide writer.
@MainActor
final class OperationApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var windows: WindowCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await windows?.start() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windows?.showMainWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let library = windows?.library else { return .terminateNow }
        if library.hasPendingInteraction {
            let alert = NSAlert()
            alert.messageText = library.operationSession.isBusy ? String(localized: "A file operation is still running") : String(localized: "A window is still working")
            alert.informativeText = String(localized: "Finish loading, the operation, or its pending dialog in every window before quitting. Completed items are retained.")
            alert.addButton(withTitle: String(localized: "Continue"))
            alert.runModal()
            return .terminateCancel
        }
        guard library.isReady else { return .terminateNow }
        guard !library.isTerminating else { return .terminateLater }
        library.isTerminating = true
        Task {
            let saved = await library.flush()
            var shouldQuit = saved
            if !saved {
                let alert = NSAlert()
                alert.messageText = String(localized: "Workspace changes could not be saved")
                alert.informativeText = library.saveFailure ?? String(localized: "Continue to retry saving, or quit and lose the latest Workspace changes. Documents are not deleted.")
                alert.addButton(withTitle: String(localized: "Continue"))
                alert.addButton(withTitle: String(localized: "Quit Without Saving"))
                shouldQuit = alert.runModal() == .alertSecondButtonReturn
            }
            if !shouldQuit { library.isTerminating = false }
            sender.reply(toApplicationShouldTerminate: shouldQuit)
        }
        return .terminateLater
    }
}
