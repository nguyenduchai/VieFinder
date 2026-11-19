import Foundation
import Testing
@testable import CaseFinder

@MainActor
struct FileBrowserViewModelTests {
    private let a = URL(fileURLWithPath: "/synthetic/A", isDirectory: true)
    private let b = URL(fileURLWithPath: "/synthetic/B", isDirectory: true)
    private let c = URL(fileURLWithPath: "/synthetic/C", isDirectory: true)

    @Test func navigationBackForwardAndBranchingMaintainHistory() async {
        let model = makeModel()
        await model.navigate(to: a)
        await model.navigate(to: b)
        await model.goBack()
        #expect(model.currentURL == a)
        #expect(model.forwardHistory == [b])
        await model.goForward()
        #expect(model.currentURL == b)
        #expect(model.backHistory == [a])
        await model.goBack()
        await model.navigate(to: c)
        #expect(model.currentURL == c)
        #expect(model.backHistory == [a])
        #expect(!model.canGoForward)
    }

    @Test func duplicateNavigationAndRefreshDoNotDuplicateHistory() async {
        let model = makeModel()
        await model.navigate(to: a)
        await model.navigate(to: b)
        await model.navigate(to: b)
        await model.refresh()
        #expect(model.backHistory == [a])
        #expect(model.pathText == b.path)
    }

    @Test func failedNavigationPreservesTheLastSuccessfulFolder() async {
        let model = makeModel(files: StubFileSystem(failing: b))
        await model.navigate(to: a)
        await model.navigate(to: b)
        #expect(model.currentURL == a)
        #expect(model.backHistory.isEmpty)
        #expect(model.failure != nil)
        #expect(!model.isLoading)
    }

    @Test func failedBackDoesNotConsumeHistory() async {
        let files = StubFileSystem()
        let model = makeModel(files: files)
        await model.navigate(to: a)
        await model.navigate(to: b)
        await files.fail(a)
        await model.goBack()
        #expect(model.currentURL == b)
        #expect(model.backHistory == [a])
        #expect(model.forwardHistory.isEmpty)
    }

    @Test func upAndTildePathNavigationWork() async {
        let access = StubFolderAccess()
        let model = makeModel(access: access)
        model.pathText = "~/Documents"
        await model.submitPath()
        #expect(model.currentURL == access.homeDirectory?.appendingPathComponent("Documents", isDirectory: true))
        await model.goUp()
        #expect(model.currentURL == access.homeDirectory)
        await model.navigate(to: URL(fileURLWithPath: "/", isDirectory: true))
        #expect(!model.canGoUp)
    }

    @Test func invalidPathDoesNotDiscardTheCurrentFolder() async {
        let model = makeModel()
        await model.navigate(to: a)
        model.pathText = "relative/folder"
        await model.submitPath()
        #expect(model.failure?.title == "Invalid folder path")
        #expect(model.currentURL == a)
    }

    @Test func unicodePathsAndSignificantTrailingSpacesArePreserved() async {
        let model = makeModel()
        model.pathText = "/synthetic/Hồ sơ vụ việc "
        await model.submitPath()
        #expect(model.currentURL?.path == "/synthetic/Hồ sơ vụ việc ")
        model.pathText = b.absoluteString
        await model.submitPath()
        #expect(model.currentURL == b)
    }

    @Test func selectedFolderUsesTheActualPanelResultAndCancelIsHarmless() async {
        let access = StubFolderAccess()
        let model = makeModel(access: access)
        access.selected = b
        await model.openFavorite(.desktop)
        #expect(access.lastHint == access.homeDirectory?.appendingPathComponent("Desktop", isDirectory: true))
        #expect(model.currentURL == b)
        access.selected = nil
        await model.chooseFolder()
        #expect(model.currentURL == b)
        #expect(model.backHistory.isEmpty)
    }

    @Test func grantedFavoriteNavigatesWithoutAnotherPanel() async {
        let access = StubFolderAccess()
        access.granted = true
        let model = makeModel(access: access)
        await model.openFavorite(.downloads)
        #expect(model.currentURL == access.homeDirectory?.appendingPathComponent("Downloads", isDirectory: true))
        #expect(access.panelCount == 0)
    }

    @Test func openingAFileUsesTheOpeningServiceAndFailureIsVisible() async {
        let opener = StubOpener()
        let file = makeItem(url: a.appendingPathComponent("sample.txt"))
        let model = makeModel(files: StubFileSystem(items: [file]), opener: opener)
        await model.navigate(to: a)
        await model.open([file.id])
        #expect(opener.opened == [file.url])
        #expect(model.currentURL == a)
        opener.fail = true
        await model.open([file.id])
        #expect(model.failure != nil)
    }

    @Test func openingDirectoryNavigatesAndClearsSelection() async {
        let folder = makeItem(url: b, directory: true)
        let opener = StubOpener()
        let model = makeModel(files: StubFileSystem(items: [folder]), opener: opener)
        await model.navigate(to: a)
        model.selection = [folder.id]
        await model.open(model.selection)
        #expect(model.currentURL == b)
        #expect(model.selection.isEmpty)
        #expect(opener.opened.isEmpty)
    }

    @Test func staleResultsCannotReplaceANewerNavigation() async {
        let files = HeldFileSystem(held: a)
        let model = makeModel(files: files)
        let first = Task { await model.navigate(to: a) }
        for await _ in files.started.prefix(1) { }
        await model.navigate(to: b)
        await files.release()
        await first.value
        #expect(model.currentURL == b)
        #expect(model.backHistory.isEmpty)
        #expect(model.failure == nil)
        #expect(!model.isLoading)
    }

    @Test func callerCancellationDoesNotCommitAResult() async {
        let files = HeldFileSystem(held: a)
        let model = makeModel(files: files)
        let task = Task { await model.navigate(to: a) }
        for await _ in files.started.prefix(1) { }
        task.cancel()
        await files.release()
        await task.value
        #expect(model.currentURL == nil)
        #expect(!model.isLoading)
        #expect(model.failure == nil)
    }

    @Test func folderFilterNarrowsVisibleItemsAndPrunesSelection() async {
        let names = ["CAM_0001.MP4", "IMG_0114.JPG", "IMG_0115.JPG", "Ảnh hiện trường"]
        let items = names.map { makeItem(url: a.appendingPathComponent($0)) }
        let model = makeModel(files: StubFileSystem(items: items))
        await model.navigate(to: a)
        model.selection = [items[0].id, items[1].id]
        model.isFilterVisible = true
        model.filterText = "img"
        #expect(model.isFiltering)
        #expect(model.visibleItems.map(\.name) == ["IMG_0114.JPG", "IMG_0115.JPG"])
        #expect(model.items.count == 4)
        #expect(model.selection == [items[1].id])
        model.filterText = "anh hien"
        #expect(model.visibleItems.map(\.name) == ["Ảnh hiện trường"])
        model.filterText = "  "
        #expect(!model.isFiltering)
        #expect(model.visibleItems.count == 4)
    }

    @Test func folderFilterClearsWhenNavigatingButNotOnRefresh() async {
        let items = [makeItem(url: a.appendingPathComponent("IMG_1.JPG"))]
        let model = makeModel(files: StubFileSystem(items: items))
        await model.navigate(to: a)
        model.isFilterVisible = true
        model.filterText = "IMG"
        await model.refresh()
        #expect(model.filterText == "IMG")
        #expect(model.isFilterVisible)
        await model.navigate(to: b)
        #expect(model.filterText.isEmpty)
        #expect(!model.isFilterVisible)
    }

    @Test func quickOpenMatchingIgnoresCaseAccentsAndD() {
        #expect("Ảnh hiện trường".caseFinderMatches("anh hien truong"))
        #expect("Đơn khởi kiện.pdf".caseFinderMatches("don khoi"))
        #expect("HS-2026-014".caseFinderMatches("hs-2026"))
        #expect("HS-2026-014".caseFinderMatches(""))
        #expect(!"HS-2026-014".caseFinderMatches("009"))
    }

    private func makeModel(files: any FileSystemProviding = StubFileSystem(), access: StubFolderAccess = StubFolderAccess(), opener: StubOpener = StubOpener()) -> FileBrowserViewModel {
        FileBrowserViewModel(files: files, access: access, opener: opener)
    }
}

private actor StubFileSystem: FileSystemProviding {
    var failing: URL?
    let items: [FileItem]
    init(failing: URL? = nil, items: [FileItem] = []) { self.failing = failing; self.items = items }
    func fail(_ url: URL) { failing = url }
    func contents(of url: URL) async throws -> [FileItem] {
        if failing == url { throw CocoaError(.fileReadNoPermission) }
        return items
    }
}

private actor HeldFileSystem: FileSystemProviding {
    let held: URL
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var continuation: CheckedContinuation<[FileItem], Never>?
    init(held: URL) {
        self.held = held
        (started, signal) = AsyncStream<Void>.makeStream()
    }
    func contents(of url: URL) async throws -> [FileItem] {
        guard url == held else { return [] }
        return await withCheckedContinuation {
            continuation = $0
            signal.yield(())
        }
    }
    func release() { continuation?.resume(returning: []); continuation = nil }
}

@MainActor
private final class StubFolderAccess: FolderAccessProviding {
    var homeDirectory: URL? = URL(fileURLWithPath: "/synthetic/home", isDirectory: true)
    var selected: URL?
    var lastHint: URL?
    var granted = false
    var panelCount = 0
    func hasGrant(for url: URL) -> Bool { granted }
    func chooseFolder(startingAt url: URL?) async -> URL? { lastHint = url; panelCount += 1; return selected }
}

@MainActor
private final class StubOpener: FileOpening {
    var opened: [URL] = []
    var fail = false
    func open(_ url: URL) throws {
        if fail { throw CocoaError(.fileReadUnknown) }
        opened.append(url)
    }
}

private func makeItem(url: URL, directory: Bool = false) -> FileItem {
    FileItem(url: url, name: url.lastPathComponent, fileExtension: directory ? nil : "txt", isDirectory: directory,
             size: directory ? nil : 3, creationDate: nil, modificationDate: nil, contentType: nil,
             isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: false)
}
