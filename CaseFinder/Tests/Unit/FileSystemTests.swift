import Foundation
import Testing
@testable import CaseFinder

struct FileSystemTests {
    @Test func shallowListingPreservesFilesAndReportsMetadata() async throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        let directory = fixture.root.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: directory.appendingPathComponent("nested.txt"))
        let file = fixture.root.appendingPathComponent("sample.txt")
        let original = Data("abc".utf8)
        try original.write(to: file)
        try Data().write(to: fixture.root.appendingPathComponent(".hidden"))
        let before = try file.resourceValues(forKeys: [.contentModificationDateKey])

        let items = try await FileSystemService().contents(of: fixture.root)
        #expect(items.map(\.name) == ["Folder", "sample.txt"])
        #expect(items.first?.isBrowsableDirectory == true)
        let item = try #require(items.last)
        #expect(item.id == file.standardizedFileURL)
        #expect(item.size == 3)
        #expect(item.fileExtension == "txt")
        #expect(item.contentType != nil)
        #expect(item.modificationDate == before.contentModificationDate)
        #expect(try Data(contentsOf: file) == original)
        #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == before.contentModificationDate)
    }

    @Test func emptyDirectoryHasNoItems() async throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        #expect(try await FileSystemService().contents(of: fixture.root).isEmpty)
    }

    @Test func missingDirectoryAndRegularFileThrow() async throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        let file = fixture.root.appendingPathComponent("file.txt")
        try Data().write(to: file)
        let remote = try #require(URL(string: "https://example.invalid"))
        for url in [fixture.root.appendingPathComponent("missing"), file, remote] {
            do {
                _ = try await FileSystemService().contents(of: url)
                Issue.record("Expected an error for a non-directory")
            } catch { #expect(!error.localizedDescription.isEmpty) }
        }
    }

    @Test func packagesAndSymbolicLinksAreNotBrowsableDirectories() async throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        let folder = fixture.root.appendingPathComponent("Folder")
        let package = fixture.root.appendingPathComponent("Example.app")
        let link = fixture.root.appendingPathComponent("Link")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        let items = try await FileSystemService().contents(of: fixture.root)
        #expect(items.first(where: { $0.name == "Example.app" })?.isPackage == true)
        #expect(items.first(where: { $0.name == "Example.app" })?.isBrowsableDirectory == false)
        #expect(items.first(where: { $0.name == "Link" })?.isSymbolicLink == true)
        #expect(items.first(where: { $0.name == "Link" })?.isBrowsableDirectory == false)
        for url in [package, link] {
            do {
                _ = try await FileSystemService().contents(of: url)
                Issue.record("Expected package/link browsing to be rejected")
            } catch { }
        }
    }

    @Test func cancellationStopsListing() async throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await FileSystemService().contents(of: fixture.root)
        }
        do {
            _ = try await task.value
            Issue.record("Expected cancellation")
        } catch is CancellationError { }
    }

    @Test func tenThousandEntriesAreListedAndNaturallySorted() async throws {
        let fixture = try BrowserFixture()
        defer { fixture.remove() }
        for index in 0..<10_000 {
            try Data().write(to: fixture.root.appendingPathComponent("file\(index).txt"))
        }
        let start = ContinuousClock.now
        let items = try await FileSystemService().contents(of: fixture.root)
        let elapsed = start.duration(to: .now)
        #expect(items.count == 10_000)
        #expect(items.first?.name == "file0.txt")
        #expect(items.last?.name == "file9999.txt")
        print("Phase 1: 10,000-entry service listing: \(elapsed)")
    }
}

struct BrowserFixture {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}
