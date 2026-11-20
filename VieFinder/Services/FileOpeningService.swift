import AppKit

@MainActor
protocol FileOpening {
    func open(_ url: URL) throws
}

@MainActor
final class FileOpeningService: FileOpening {
    private let openURL: (URL) -> Bool

    init(openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.openURL = openURL
    }

    func open(_ url: URL) throws {
        guard url.isFileURL, openURL(url) else {
            throw BrowserFailure(title: String(localized: "Unable to open file"), reason: String(localized: "macOS could not open this item with its default application. Check that it still exists and has an associated application."), url: url)
        }
    }
}
