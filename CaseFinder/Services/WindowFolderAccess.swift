import AppKit

/// Shares grants while binding every panel to its originating Workspace window.
@MainActor
final class WindowFolderAccess: FolderAccessProviding {
    private let access: any WorkspaceAccessProviding
    private let window: @MainActor () -> NSWindow?
    init(access: any WorkspaceAccessProviding, window: @escaping @MainActor () -> NSWindow?) {
        self.access = access; self.window = window
    }
    var homeDirectory: URL? { access.homeDirectory }
    func hasGrant(for url: URL) -> Bool { access.hasGrant(for: url) }
    func chooseFolder(startingAt url: URL?) async -> URL? {
        await access.chooseFolder(startingAt: url, window: window())
    }
    func chooseDestination(startingAt url: URL?, move: Bool) async -> URL? {
        await access.chooseDestination(startingAt: url, move: move, window: window())
    }
}
