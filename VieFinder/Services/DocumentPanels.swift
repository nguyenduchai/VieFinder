import AppKit
import UniformTypeIdentifiers

@MainActor
enum DocumentPanels {
    static func files(archive: Bool, startingAt url: URL?, window: NSWindow?) async -> [URL] {
        let panel = NSOpenPanel()
        panel.title = archive ? String(localized: "Choose ZIP, TAR or GZIP Archive") : String(localized: "Add PDF or Image Documents")
        panel.canChooseDirectories = false; panel.canChooseFiles = true; panel.canCreateDirectories = false
        panel.allowsMultipleSelection = !archive; panel.directoryURL = url
        panel.allowedContentTypes = archive ? ["zip", "tar", "gz", "tgz"].compactMap { UTType(filenameExtension: $0) } : [.pdf, .image]
        let response: NSApplication.ModalResponse
        if let window { response = await panel.beginSheetModal(for: window) }
        else { response = await panel.begin() }
        return response == .OK ? panel.urls : []
    }
}
