import Foundation
import Testing
@testable import CaseFinder

@MainActor
struct CloudFileTests {
    @Test func statusesComeOnlyFromPublicUbiquitousMetadata() {
        func state(_ status: URLUbiquitousItemDownloadingStatus?, downloading: Bool? = nil, uploading: Bool? = nil,
                   error: String? = nil, conflicts: Bool? = nil) -> CloudFileState? {
            CloudFileState.from(isUbiquitous: true, status: status, downloading: downloading,
                                uploading: uploading, error: error, conflicts: conflicts)
        }
        #expect(state(.notDownloaded) == .cloudOnly)
        #expect(state(.current) == .availableLocally)
        #expect(state(.downloaded) == .downloadedNeedsUpdate)
        #expect(state(nil) == .unknown)
        #expect(state(.notDownloaded, downloading: true) == .downloading)
        #expect(state(.current, uploading: true) == .uploading)
        #expect(state(.current, uploading: true, error: "Quota") == .syncIssue("Quota"))
        #expect(state(.current, conflicts: true)?.title == "Sync issue")
        #expect(CloudFileState.from(isUbiquitous: nil, status: .current, downloading: true, uploading: true, error: "Error", conflicts: true) == nil)
        #expect(CloudFileState.from(isUbiquitous: false, status: .notDownloaded, downloading: nil, uploading: nil, error: nil, conflicts: nil) == nil)
    }

    @Test func localFileHasNoInventedCloudStateAndCannotRequestDownload() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinder-Cloud-\(UUID()).txt")
        let original = Data("synthetic cloud test".utf8)
        try original.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let before = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let cloud = CloudFileService()
        #expect(try await cloud.states(for: [url]).isEmpty)
        await #expect(throws: BrowserFailure.self) { try await cloud.requestDownload(at: url) }
        #expect(try Data(contentsOf: url) == original)
        #expect(try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == before)
    }

    @Test func cloudOnlyOpenRequestsDownloadWithoutOpeningOrClaimingCompletion() async {
        let fixture = CloudFixture()
        await fixture.browser.navigate(to: fixture.folder)
        await fixture.browser.open([fixture.item.url])
        #expect(await fixture.cloud.requests == [fixture.item.url])
        #expect(fixture.opener.opened.isEmpty)
        #expect(fixture.browser.cloudMessage?.contains("requested") == true)
        #expect(fixture.browser.items.first?.cloudState == .cloudOnly)
        #expect(!fixture.browser.isRequestingDownload)
        await fixture.cloud.setState(.availableLocally)
        await fixture.browser.refreshCloudStates()
        await fixture.browser.open([fixture.item.url])
        #expect(fixture.opener.opened == [fixture.item.url])
    }

    @Test func explicitDownloadFailureIsVisibleAndDoesNotFakeDownloadingState() async {
        let fixture = CloudFixture()
        await fixture.browser.navigate(to: fixture.folder)
        fixture.browser.selection = [fixture.item.url]
        await fixture.cloud.setFailure(true)
        await fixture.browser.downloadSelection()
        #expect(fixture.browser.failure?.title == "Unable to request iCloud download")
        #expect(fixture.browser.cloudMessage == nil)
        #expect(fixture.browser.items.first?.cloudState == .cloudOnly)
        #expect(fixture.browser.selection == [fixture.item.url])
    }

    @Test func metadataRefreshPreservesSelectionHistoryDraftAndNavigationError() async {
        let fixture = CloudFixture()
        await fixture.browser.navigate(to: fixture.folder)
        fixture.browser.pathText = "/unfinished/draft"
        fixture.browser.selection = [fixture.item.url]
        fixture.browser.failure = BrowserFailure(title: "Keep", reason: "Keep", url: nil)
        await fixture.cloud.setState(.uploading)
        await fixture.browser.refreshCloudStates()
        #expect(fixture.browser.items.first?.cloudState == .uploading)
        #expect(fixture.browser.pathText == "/unfinished/draft")
        #expect(fixture.browser.selection == [fixture.item.url])
        #expect(fixture.browser.backHistory.isEmpty)
        #expect(fixture.browser.failure?.title == "Keep")
    }
    @Test func lateMetadataCannotReplaceANewerRefreshOrNavigation() async {
        let fixture = CloudFixture()
        let cloud = HeldCloud()
        let browser = FileBrowserViewModel(files: CloudFiles(item: fixture.item), access: CloudAccess(), opener: fixture.opener, cloud: cloud)
        await browser.navigate(to: fixture.folder)
        let old = Task { await browser.refreshCloudStates() }
        for await _ in cloud.started.prefix(1) { }
        await browser.refreshCloudStates()
        #expect(browser.items.first?.cloudState == .availableLocally)
        await cloud.release()
        await old.value
        #expect(browser.items.first?.cloudState == .availableLocally)
        // Another held result may finish after navigation has invalidated its revision.
        await cloud.holdNext()
        let pending = Task { await browser.refreshCloudStates() }
        for await _ in cloud.started.prefix(1) { }
        await browser.navigate(to: URL(fileURLWithPath: "/synthetic/Other"))
        await cloud.release()
        await pending.value
        #expect(browser.currentURL?.path == "/synthetic/Other")
        #expect(browser.items.first?.cloudState == .cloudOnly)
    }

}

@MainActor private struct CloudFixture {
    let folder = URL(fileURLWithPath: "/synthetic/Cloud")
    let item: FileItem
    let browser: FileBrowserViewModel
    let cloud = TestCloud()
    let opener = CloudOpener()
    init() {
        item = FileItem(url: folder.appendingPathComponent("sample.txt"), name: "sample.txt", fileExtension: "txt",
                        isDirectory: false, size: 2, creationDate: nil, modificationDate: nil, contentType: nil,
                        isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: false, cloudState: .cloudOnly)
        browser = FileBrowserViewModel(files: CloudFiles(item: item), access: CloudAccess(), opener: opener, cloud: cloud)
    }
}
private actor CloudFiles: FileSystemProviding {
    let item: FileItem
    init(item: FileItem) { self.item = item }
    func contents(of url: URL) -> [FileItem] { [item] }
}
private actor TestCloud: CloudFileProviding {
    private(set) var requests: [URL] = []
    var state = CloudFileState.cloudOnly
    var fails = false
    func setState(_ state: CloudFileState) { self.state = state }
    func setFailure(_ value: Bool) { fails = value }
    func states(for urls: [URL]) -> [URL: CloudFileState] { Dictionary(uniqueKeysWithValues: urls.map { ($0, state) }) }
    func requestDownload(at url: URL) throws { if fails { throw CocoaError(.fileReadNoPermission) }; requests.append(url) }
}
@MainActor private final class CloudAccess: FolderAccessProviding {
    var homeDirectory: URL? { nil }
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) -> URL? { nil }
}
@MainActor private final class CloudOpener: FileOpening {
    var opened: [URL] = []
    func open(_ url: URL) { opened.append(url) }
}

private actor HeldCloud: CloudFileProviding {
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<[URL: CloudFileState], Never>?
    private var urls: [URL] = []
    private var hold = true
    init() { (started, signal) = AsyncStream.makeStream() }
    func holdNext() { hold = true }
    func states(for urls: [URL]) async -> [URL: CloudFileState] {
        if hold {
            hold = false; self.urls = urls
            return await withCheckedContinuation { continuation = $0; signal.yield(()) }
        }
        return Dictionary(uniqueKeysWithValues: urls.map { ($0, .availableLocally) })
    }
    func release() { continuation?.resume(returning: Dictionary(uniqueKeysWithValues: urls.map { ($0, .uploading) })); continuation = nil }
    func requestDownload(at url: URL) {}
}
