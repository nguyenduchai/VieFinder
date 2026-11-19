import AppKit

struct FileClipboardContents {
    let urls: [URL]
    let isCut: Bool
}

/// Cut is an in-process intent, not a deletion and not a trusted external marker.
@MainActor
final class FileClipboardService {
    private let pasteboard: NSPasteboard
    private var cutURLs: [URL] = []
    private var ownedChangeCount: Int?

    init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    func write(_ urls: [URL], cut: Bool) {
        pasteboard.clearContents()
        guard pasteboard.writeObjects(urls.map { $0 as NSURL }) else { return }
        cutURLs = cut ? urls : []
        ownedChangeCount = pasteboard.changeCount
    }

    /// Read only when Paste is explicitly invoked, not during view updates.
    func read() -> FileClipboardContents {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        return FileClipboardContents(urls: urls, isCut: ownedChangeCount == pasteboard.changeCount && urls == cutURLs && !cutURLs.isEmpty)
    }

    func consumed(_ urls: [URL]) {
        guard ownedChangeCount == pasteboard.changeCount else { cutURLs = []; return }
        cutURLs.removeAll { urls.contains($0) }
        if cutURLs.isEmpty { pasteboard.clearContents(); ownedChangeCount = nil }
        else {
            pasteboard.clearContents()
            pasteboard.writeObjects(cutURLs.map { $0 as NSURL })
            ownedChangeCount = pasteboard.changeCount
        }
    }
}
