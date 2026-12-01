import AppKit
import Testing
@testable import VieFinder

@MainActor
struct ListPresentationTests {
    @Test func columnPreferenceKeepsStandardOrderAndIgnoresUnknownNames() {
        #expect(ListColumn.decode(ListColumn.defaultStorage) == [.size, .kind, .modified, .iCloud])
        #expect(ListColumn.decode("iCloud,Date Added,Bogus,Size") == [.size, .added, .iCloud])
        #expect(ListColumn.encode([.iCloud, .created, .size]) == "Size,Date Created,iCloud")
        #expect(ListColumn.decode("").isEmpty)
    }

    @Test func iCloudStatesHaveDistinctBadgesAndOnlyCloudOnlyOffersDownload() {
        let states: [CloudFileState] = [.cloudOnly, .downloading, .availableLocally, .downloadedNeedsUpdate, .uploading, .unknown, .syncIssue("x")]
        #expect(Set(states.map(\.symbolName)).count == states.count)
        #expect(states.allSatisfy { NSImage(systemSymbolName: $0.symbolName, accessibilityDescription: nil) != nil })
        #expect(states.filter(\.canRequestDownload) == [.cloudOnly])
        #expect(CloudFileState.syncIssue("x").emphasis == .attention && CloudFileState.uploading.emphasis == .active)
    }

    @Test func listingReadsDateAddedAndRealIconsAreCached() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        try Data("a".utf8).write(to: disk.root.appendingPathComponent("report.pdf"))
        let item = try #require(try await FileSystemService().contents(of: disk.root).first)
        #expect(item.dateAdded != nil)
        let icon = FileIcons.icon(for: item)
        #expect(icon.size.width > 0 && FileIcons.icon(for: item) === icon)
        #expect(FileIcons.icon(for: item, protected: true) !== icon)
    }

    @Test func folderWatcherReportsDirectChangesButNotDeepOnes() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let deep = disk.root.appendingPathComponent("Sub/Deeper", isDirectory: true)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try await Task.sleep(for: .milliseconds(300))
        var count = 0
        let watcher = try #require(FolderWatcher(disk.root) { count += 1 })
        defer { watcher.stop() }
        try await Task.sleep(for: .milliseconds(500))
        count = 0
        try Data("deep".utf8).write(to: deep.appendingPathComponent("ignored.txt"))
        try await Task.sleep(for: .milliseconds(900))
        #expect(count == 0)
        try Data("direct".utf8).write(to: disk.root.appendingPathComponent("added.txt"))
        for _ in 0..<40 where count == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(count > 0)
    }
}
