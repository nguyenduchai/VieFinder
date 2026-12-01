import Foundation
import Observation

@MainActor
@Observable
final class FileBrowserViewModel {
    private let files: any FileSystemProviding
    private let access: any FolderAccessProviding
    private let cloud: any CloudFileProviding
    private let unavailableVolume: @MainActor (URL) -> URL?
    private var listingURL: URL?
    private var cloudRevision = 0
    private var failedListingURL: URL?
    private(set) var unavailableVolumeURL: URL?
    private(set) var isRequestingDownload = false
    private(set) var cloudMessage: String?
    private let opener: any FileOpening
    private let allowsFolderChoosing: @MainActor () -> Bool
    private var activeListing: Task<[FileItem], Error>?
    private let evidence: EvidenceProtection?
    private var revision = 0
    private var pendingExternalRefresh = false
    var didChange: (@MainActor () -> Void)?
    private var unavailableSavedURL: URL?
    var savedState: SavedPane {
        SavedPane(url: currentURL ?? unavailableSavedURL, backHistory: backHistory, forwardHistory: forwardHistory)
    }

    private(set) var currentURL: URL?
    private(set) var items: [FileItem] = []
    private(set) var backHistory: [URL] = []
    private(set) var forwardHistory: [URL] = []
    private(set) var isLoading = false
    private(set) var isChoosingFolder = false
    var selection: Set<URL> = []
    var pathText = ""
    /// Type-to-filter for the listed folder only; never scans subfolders.
    var filterText = "" {
        didSet {
            guard filterText != oldValue, isFiltering else { return }
            selection.formIntersection(visibleItems.map(\.id))
        }
    }
    var isFilterVisible = false
    var isFiltering: Bool { !filterText.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Items shown by the views: the listing narrowed by `filterText`.
    var visibleItems: [FileItem] {
        let query = filterText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return items.filter { $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
    var failure: BrowserFailure?
    var operationsInProgress = false
    var showHiddenFiles = false

    var canGoBack: Bool { !backHistory.isEmpty }
    var canGoForward: Bool { !forwardHistory.isEmpty }
    var canGoUp: Bool { currentURL.map { $0.deletingLastPathComponent() != $0 } ?? false }
    var canChooseFolder: Bool { !isChoosingFolder && !operationsInProgress && !isRequestingDownload && allowsFolderChoosing() }

    init(files: any FileSystemProviding, access: any FolderAccessProviding, opener: any FileOpening,
         cloud: any CloudFileProviding = CloudFileService(),
         evidence: EvidenceProtection? = nil, evidenceGuard: EvidenceAccessGuard? = nil,
         unavailableVolume: @escaping @MainActor (URL) -> URL? = { _ in nil },
         allowsFolderChoosing: @escaping @MainActor () -> Bool = { true }) {
        self.files = files
        self.access = access
        self.opener = opener
        self.evidence = evidence
        if let evidenceGuard { self.cloud = EvidenceCloudFileService(service: cloud, guardService: evidenceGuard) }
        else { self.cloud = cloud }
        self.unavailableVolume = unavailableVolume
        self.allowsFolderChoosing = allowsFolderChoosing
    }

    func chooseFolder(startingAt url: URL? = nil) async {
        guard canChooseFolder else { return }
        isChoosingFolder = true
        let selected = await access.chooseFolder(startingAt: url ?? currentURL)
        isChoosingFolder = false
        // Only the native panel owns this lock; listing a large chosen folder
        // must not prevent the user from activating another pane.
        if let selected { await navigate(to: selected) }
    }

    func favoriteURL(_ location: FavoriteLocation) -> URL? {
        access.homeDirectory?.appendingPathComponent(location.rawValue, isDirectory: true)
    }

    func openFavorite(_ location: FavoriteLocation) async {
        guard let url = favoriteURL(location) else {
            await chooseFolder()
            return
        }
        if access.hasGrant(for: url) { await navigate(to: url) }
        else { await chooseFolder(startingAt: url) }
    }

    /// The account-relative URL is a chooser hint, not a discovered container or permission.
    var iCloudDriveHint: URL? { access.homeDirectory?.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true) }

    func openICloudDrive() async {
        if let hint = iCloudDriveHint { await openStorage(hint) }
        else { await chooseFolder() }
    }

    func openStorage(_ url: URL) async {
        guard canChooseFolder else { return }
        if access.hasGrant(for: url) { await navigate(to: url) }
        else { await chooseFolder(startingAt: url) }
    }

    var canDownloadSelection: Bool {
        canChooseFolder && !isLoading && unavailableVolumeURL == nil &&
        !items.contains { selection.contains($0.id) && evidence?.source(containing: $0.url) != nil } &&
        items.contains { selection.contains($0.id) && $0.cloudState != nil }
    }

    func downloadSelection() async {
        guard canDownloadSelection else { return }
        await requestDownloads(items.filter { selection.contains($0.id) && $0.cloudState != nil }.map(\.url))
    }

    /// Clicking a cloud-only item's iCloud badge, as in Finder.
    func downloadItem(_ url: URL) async {
        guard let item = items.first(where: { $0.url == url }), item.cloudState?.canRequestDownload == true else { return }
        await requestDownloads([url])
    }

    private func requestDownloads(_ urls: [URL]) async {
        guard canChooseFolder, !urls.isEmpty else { return }
        isRequestingDownload = true
        cloudMessage = nil
        defer { isRequestingDownload = false }
        do {
            for url in urls {
                if evidence?.source(containing: url) != nil { throw EvidenceError.readOnly(url) }
                try await cloud.requestDownload(at: url)
            }
            cloudMessage = String(localized: "Download requested. macOS manages progress; open the item again when it is available locally.")
        } catch { failure = BrowserFailure(title: String(localized: "Unable to request iCloud download"), reason: error.localizedDescription, url: urls.first) }
        await refreshCloudStates()
    }

    /// Only visible panes call this; no recursive metadata query or content read.
    func refreshCloudStates() async {
        guard !isLoading, !operationsInProgress, unavailableVolumeURL == nil else { return }
        let urls = items.filter { $0.cloudState != nil }.map(\.url)
        guard !urls.isEmpty else { return }
        cloudRevision += 1
        let request = cloudRevision
        do {
            let states = try await cloud.states(for: urls)
            guard request == cloudRevision else { return }
            for index in items.indices where items[index].cloudState != nil {
                items[index].cloudState = states[items[index].url] ?? .unknown
            }
        } catch { /* A later poll can retry; do not replace navigation errors. */ }
    }

    var canRetryLocation: Bool { failedListingURL != nil || unavailableVolumeURL != nil }
    var retryURL: URL? { failedListingURL ?? currentURL ?? unavailableSavedURL }
    func retryLocation() async { if let retryURL { await navigate(to: retryURL) } }

    func storageDidUnmount(_ root: URL) {
        let targetAffected = listingURL.map { storageContains(root, $0) } ?? false
        let currentAffected = (currentURL ?? unavailableSavedURL).map { storageContains(root, $0) } ?? false
        guard targetAffected || currentAffected else { return }
        let affectedURL = targetAffected ? listingURL : currentURL ?? unavailableSavedURL
        if currentURL == nil, unavailableSavedURL == nil { unavailableSavedURL = affectedURL; pathText = affectedURL?.path ?? pathText }
        if targetAffected {
            revision += 1; activeListing?.cancel(); activeListing = nil; listingURL = nil; isLoading = false
            pendingExternalRefresh = false
        }
        cloudRevision += 1
        if currentAffected { items = []; selection = []; unavailableVolumeURL = root }
        failedListingURL = affectedURL
        failure = Self.volumeFailure(root, at: affectedURL)
    }

    static func volumeFailure(_ root: URL, at url: URL?) -> BrowserFailure {
        BrowserFailure(title: String(localized: "Volume disconnected"), reason: String(localized: "\(root.lastPathComponent) is no longer mounted. Reconnect it, refresh Storage, then Retry. The saved path is retained; file operations must be started again explicitly."), url: url)
    }

    func submitPath() async {
        var path = pathText.trimmingCharacters(in: .newlines)
        if path == "~" || path.hasPrefix("~/"), let home = access.homeDirectory {
            path = home.path + path.dropFirst()
        }
        let url: URL
        if path.hasPrefix("/") { url = URL(fileURLWithPath: path, isDirectory: true) }
        else if let parsed = URL(string: path), parsed.isFileURL { url = parsed }
        else {
            failure = BrowserFailure(title: String(localized: "Invalid folder path"), reason: String(localized: "Enter an absolute folder path, ~/path, or a file URL."), url: nil)
            return
        }
        await navigate(to: url)
    }

    func navigate(to url: URL) async {
        guard !operationsInProgress, !isRequestingDownload else { return }
        await load(url, action: .visit)
    }
    func goBack() async {
        guard !operationsInProgress, !isRequestingDownload else { return }
        if let url = backHistory.last { await load(url, action: .back) }
    }
    func goForward() async {
        guard !operationsInProgress, !isRequestingDownload else { return }
        if let url = forwardHistory.last { await load(url, action: .forward) }
    }
    func goUp() async {
        if let currentURL, canGoUp { await navigate(to: currentURL.deletingLastPathComponent()) }
    }
    func refresh() async {
        guard !operationsInProgress, !isRequestingDownload else { return }
        if let currentURL { await load(currentURL, action: .reload) }
    }

    func refreshAfterOperations() async {
        if let currentURL { await load(currentURL, action: .reload) }
    }

    func restore(_ state: SavedPane, loadContents: Bool = true) async {
        backHistory = state.backHistory
        forwardHistory = state.forwardHistory
        unavailableSavedURL = state.url
        if let url = state.url {
            pathText = url.path
            if loadContents { await load(url, action: .reload) }
        }
    }

    /// A sibling pane's mutation must not clear this pane's selection, history,
    /// draft path, or an existing error. Defer until a pending navigation commits.
    func refreshFromOtherPane() async {
        if isLoading { pendingExternalRefresh = true; return }
        guard !operationsInProgress, let currentURL else { return }
        await load(currentURL, action: .externalRefresh)
    }

    func open(_ ids: Set<URL>) async {
        guard !operationsInProgress, !isRequestingDownload, !isLoading, ids.count == 1, let id = ids.first,
              let item = items.first(where: { $0.id == id }) else { return }
        if item.cloudState == .cloudOnly { await requestDownloads([item.url]); return }
        if item.isBrowsableDirectory { await navigate(to: item.url) }
        else {
            do { try opener.open(item.url) }
            catch { failure = BrowserFailure(title: String(localized: "Unable to open \(item.name)"), reason: error.localizedDescription, url: item.url) }
        }
    }

    private enum NavigationAction { case visit, back, forward, reload, externalRefresh }

    private func load(_ url: URL, action: NavigationAction) async {
        if let root = unavailableVolume(url) {
            failedListingURL = url
            failure = Self.volumeFailure(root, at: url)
            return
        }
        revision += 1
        cloudRevision += 1
        cloudMessage = nil
        listingURL = url
        let request = revision
        activeListing?.cancel()
        let target = url.standardizedFileURL
        let files = files
        let showHiddenFiles = showHiddenFiles
        let listing = Task { try await files.contents(of: target, showHiddenFiles: showHiddenFiles) }
        activeListing = listing
        isLoading = true
        if action != .externalRefresh { failure = nil }
        defer {
            if revision == request {
                isLoading = false
                activeListing = nil
                listingURL = nil
                if pendingExternalRefresh {
                    pendingExternalRefresh = false
                    Task { [weak self] in
                        guard let self, revision == request else { return }
                        await refreshFromOtherPane()
                    }
                }
            }
        }
        do {
            let loaded = try await withTaskCancellationHandler {
                try await listing.value
            } onCancel: { listing.cancel() }
            try Task.checkCancellation()
            guard revision == request else { return }
            switch action {
            case .visit:
                if let currentURL, currentURL != target {
                    backHistory.append(currentURL)
                    forwardHistory.removeAll()
                }
            case .back:
                if let currentURL { forwardHistory.append(currentURL) }
                _ = backHistory.popLast()
            case .forward:
                if let currentURL { backHistory.append(currentURL) }
                _ = forwardHistory.popLast()
            case .reload, .externalRefresh: break
            }
            if currentURL != target { filterText = ""; isFilterVisible = false }
            currentURL = target
            unavailableSavedURL = nil
            failedListingURL = nil
            unavailableVolumeURL = nil
            items = loaded
            if action == .externalRefresh {
                selection.formIntersection(loaded.map(\.id))
            } else {
                pathText = target.path
                selection.removeAll()
            }
            didChange?()
        } catch is CancellationError {
            // A superseded/cancelled request must not alter visible navigation state.
        } catch {
            guard revision == request else { return }
            failedListingURL = target
            failure = BrowserFailure(title: String(localized: "Unable to open \(target.lastPathComponent.isEmpty ? target.path : target.lastPathComponent)"), reason: String(localized: "\(error.localizedDescription) You can choose the folder again to grant access, or check that it still exists."), url: target)
        }
    }
}
