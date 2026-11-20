import AppKit
import Darwin

@MainActor
protocol FolderAccessProviding {
    var homeDirectory: URL? { get }
    func hasGrant(for url: URL) -> Bool
    func chooseFolder(startingAt url: URL?) async -> URL?
    func chooseDestination(startingAt url: URL?, move: Bool) async -> URL?
}

extension FolderAccessProviding {
    func chooseDestination(startingAt url: URL?, move: Bool) async -> URL? {
        await chooseFolder(startingAt: url)
    }
}

@MainActor
protocol WorkspaceAccessProviding: AnyObject, FolderAccessProviding {
    var bookmarks: [FolderBookmark] { get }
    var persistenceIssue: String? { get }
    var didChange: (@MainActor () -> Void)? { get set }
    func restoreBookmarks(_ bookmarks: [FolderBookmark]) async
    func restoredURL(for url: URL) -> URL
    func chooseFolder(startingAt url: URL?, window: NSWindow?) async -> URL?
    func chooseDestination(startingAt url: URL?, move: Bool, window: NSWindow?) async -> URL?
}

extension WorkspaceAccessProviding {
    func chooseFolder(startingAt url: URL?, window: NSWindow?) async -> URL? { await chooseFolder(startingAt: url) }
    func chooseDestination(startingAt url: URL?, move: Bool, window: NSWindow?) async -> URL? {
        await chooseDestination(startingAt: url, move: move)
    }
}

/// Owns read/write grants and app-scoped bookmarks obtained through the system panel.
@MainActor
final class FolderAccessService: WorkspaceAccessProviding {
    let homeDirectory: URL?
    private var grants: [URL] = []
    private let bookmarkService: any BookmarkProviding
    private var relocatedRoots: [(original: URL, resolved: URL)] = []
    private var failedBookmarkURLs: Set<URL> = []
    private(set) var bookmarks: [FolderBookmark] = []
    private(set) var persistenceIssue: String?
    var didChange: (@MainActor () -> Void)?

    init(bookmarkService: any BookmarkProviding = BookmarkService()) {
        self.bookmarkService = bookmarkService
        // Foundation's home-directory APIs can return the sandbox container.
        // The public POSIX account API supplies a location hint, never permission.
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        let suggested = sysconf(_SC_GETPW_R_SIZE_MAX)
        var buffer = [CChar](repeating: 0, count: suggested > 0 ? Int(suggested) : 16_384)
        let path: String? = buffer.withUnsafeMutableBufferPointer { storage in
            guard getpwuid_r(getuid(), &entry, storage.baseAddress, storage.count, &result) == 0,
                  result != nil, let directory = entry.pw_dir else { return nil }
            return String(cString: directory)
        }
        homeDirectory = path.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    deinit {
        // Open panels start scope automatically; balance each accepted selection.
        for grant in grants { grant.stopAccessingSecurityScopedResource() }
    }

    func hasGrant(for url: URL) -> Bool {
        let components = url.standardizedFileURL.pathComponents
        return grants.contains { components.starts(with: $0.standardizedFileURL.pathComponents) }
    }

    func restoreBookmarks(_ saved: [FolderBookmark]) async {
        bookmarks = saved
        failedBookmarkURLs = []
        for (index, bookmark) in saved.enumerated() {
            do {
                let resolved = try await bookmarkService.resolve(bookmark.data)
                guard resolved.url.startAccessingSecurityScopedResource() else { failedBookmarkURLs.insert(bookmark.originalURL); continue }
                grants.append(resolved.url)
                relocatedRoots.append((bookmark.originalURL, resolved.url.standardizedFileURL))
                if resolved.stale {
                    // Keep the previous token if renewal fails; never drop a grant silently.
                    bookmarks[index].data = try await bookmarkService.create(for: resolved.url)
                }
            } catch { failedBookmarkURLs.insert(bookmark.originalURL) }
        }
        updateRestoreIssue()
    }

    private func updateRestoreIssue() {
        persistenceIssue = failedBookmarkURLs.isEmpty ? nil : String(localized: "\(failedBookmarkURLs.count) saved folder permission(s) could not be restored or renewed. Paths are retained. Choose those folders again to grant access.")
    }

    func restoredURL(for url: URL) -> URL {
        let components = url.standardizedFileURL.pathComponents
        let roots = relocatedRoots.sorted { $0.original.pathComponents.count > $1.original.pathComponents.count }
        for root in roots where components.starts(with: root.original.pathComponents) {
            return components.dropFirst(root.original.pathComponents.count).reduce(root.resolved) { $0.appendingPathComponent($1) }
        }
        return url
    }

    func chooseFolder(startingAt url: URL?) async -> URL? {
        await chooseFolder(startingAt: url, window: NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow)
    }

    func chooseFolder(startingAt url: URL?, window: NSWindow?) async -> URL? {
        await selectFolder(startingAt: url, title: String(localized: "Open Folder"), prompt: String(localized: "Open"),
                           message: String(localized: "Choose a folder to browse and manage. File changes require an explicit command."), window: window)
    }

    func chooseDestination(startingAt url: URL?, move: Bool) async -> URL? {
        await chooseDestination(startingAt: url, move: move, window: NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow)
    }

    func chooseDestination(startingAt url: URL?, move: Bool, window: NSWindow?) async -> URL? {
        await selectFolder(startingAt: url, title: move ? String(localized: "Move Items") : String(localized: "Copy Items"), prompt: "Choose",
                           message: String(localized: "Choose the destination folder for the selected items."), window: window)
    }

    private func selectFolder(startingAt url: URL?, title: String, prompt: String, message: String, window: NSWindow?) async -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = prompt
        panel.message = message
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = url
        // Keep the chooser attached to the visible application window. This
        // avoids an independent app-modal panel being obscured during focus
        // changes; the fallback still supports a command without a window.
        let response: NSApplication.ModalResponse
        if let window {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = await panel.begin()
        }
        guard response == .OK, let selected = panel.url else { return nil }
        grants.append(selected)
        do {
            let data = try await bookmarkService.create(for: selected)
            let selectedComponents = selected.standardizedFileURL.pathComponents
            bookmarks.removeAll { $0.originalURL.standardizedFileURL.pathComponents.starts(with: selectedComponents) }
            bookmarks.append(FolderBookmark(originalURL: selected.standardizedFileURL, data: data))
            failedBookmarkURLs = failedBookmarkURLs.filter { !$0.standardizedFileURL.pathComponents.starts(with: selectedComponents) }
            updateRestoreIssue()
        } catch {
            persistenceIssue = String(localized: "This folder is available for this session, but its permission could not be saved: \(error.localizedDescription) Choose it again after reopening.")
        }
        didChange?()
        return selected.standardizedFileURL
    }
}
