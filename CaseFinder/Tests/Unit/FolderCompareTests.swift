import Darwin
import Foundation
import Testing
@testable import CaseFinder

struct FolderCompareTests {
    @Test func metadataClassifiesRelativePathsHiddenEntriesTypesAndEmptyFoldersWithoutHashing() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        try f.file("same.txt", "abc", left: true); try f.file("same.txt", "abc", left: false)
        try f.file("size.txt", "abc", left: true); try f.file("size.txt", "longer", left: false)
        try f.file("date.txt", "abc", left: true); let dated = try f.file("date.txt", "abc", left: false)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: dated.path)
        try f.file("Nested/left.txt", "left", left: true); try f.file("right.txt", "right", left: false)
        try f.file(".hidden", "x", left: true); try f.file("Case.txt", "x", left: true); try f.file("case.txt", "x", left: false)
        try FileManager.default.createDirectory(at: f.left.appendingPathComponent("empty"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: f.right.appendingPathComponent("empty"), withIntermediateDirectories: true)
        let hasher = CountingCompareHash()
        let result = try await FolderCompareService(hasher: hasher).compare(f.left, f.right, progress: { _ in })
        let rows = Dictionary(uniqueKeysWithValues: result.rows.map { ($0.relativePath, $0) })
        #expect(rows["same.txt"]?.status == .same)
        #expect(rows["size.txt"]?.status == .different && rows["date.txt"]?.status == .different)
        #expect(rows["Nested/left.txt"]?.status == .onlyLeft && rows["right.txt"]?.status == .onlyRight)
        #expect(rows[".hidden"]?.status == .onlyLeft && rows["empty"]?.status == .same)
        #expect(rows["Case.txt"]?.status == .onlyLeft && rows["case.txt"]?.status == .onlyRight)
        #expect(await hasher.calls == 0)
    }

    @Test func hashDetectsSameMetadataDifferentContentsAndConfirmsEqualBytesDespiteDates() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        try f.file("same-size", "abc", left: true); try f.file("same-size", "xyz", left: false)
        try f.file("same-content", "abc", left: true); let right = try f.file("same-content", "abc", left: false)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)], ofItemAtPath: right.path)
        let service = FolderCompareService()
        let result = try await service.compare(f.left, f.right, progress: { _ in })
        let row = try #require(result.rows.first { $0.relativePath == "same-size" })
        #expect(row.status == .same && row.leftSHA256 == nil)
        let different = try await service.hash(row, in: result, progress: { _ in })
        #expect(different.status == .different && different.hashedAt != nil)
        let equal = try await service.hash(try #require(result.rows.first { $0.relativePath == "same-content" }), in: result, progress: { _ in })
        #expect(equal.metadataStatus == .different && equal.status == .same)
        #expect(equal.leftSHA256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(equal.leftSHA256 == equal.rightSHA256)
    }

    @Test func symlinkTreesAndSpecialFilesAreNotFollowedOrRead() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        let outside = f.root.appendingPathComponent("Outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: outside.appendingPathComponent("outside-only"))
        for root in [f.left, f.right] {
            try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
            #expect(mkfifo(root.appendingPathComponent("pipe").path, 0o600) == 0)
        }
        let service = FolderCompareService()
        let result = try await service.compare(f.left, f.right, progress: { _ in })
        #expect(result.rows.count == 2 && result.rows.allSatisfy { $0.status == .unavailable && !$0.canHash })
        await #expect(throws: (any Error).self) { try await service.compare(f.left.appendingPathComponent("link"), f.right, progress: { _ in }) }
    }

    @Test func missingRootFailsInsteadOfPublishingOnlySideResultsAndTypeMismatchIsDifferent() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        try f.file("entry/child", "x", left: true); try f.file("entry", "x", left: false)
        let service = FolderCompareService()
        let result = try await service.compare(f.left, f.right, progress: { _ in })
        #expect(result.rows.first { $0.relativePath == "entry" }?.status == .different)
        await #expect(throws: (any Error).self) { try await service.compare(f.left, f.root.appendingPathComponent("missing"), progress: { _ in }) }
    }

    @Test func changedOrSubstitutedPathsCannotReuseSnapshotHashClaims() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        let left = try f.file("Nested/file", "abc", left: true); try f.file("Nested/file", "abc", left: false)
        let service = FolderCompareService()
        let result = try await service.compare(f.left, f.right, progress: { _ in })
        let row = try #require(result.rows.first { $0.relativePath == "Nested/file" })
        try Data("changed".utf8).write(to: left)
        await #expect(throws: FolderCompareFailure.self) { try await service.hash(row, in: result, progress: { _ in }) }
        let again = try await service.compare(f.left, f.right, progress: { _ in })
        let originalDirectory = f.left.appendingPathComponent("Nested")
        try FileManager.default.moveItem(at: originalDirectory, to: f.root.appendingPathComponent("Moved"))
        try FileManager.default.createSymbolicLink(at: originalDirectory, withDestinationURL: f.root.appendingPathComponent("Moved"))
        await #expect(throws: FolderCompareFailure.self) { try await service.hash(try #require(again.rows.first { $0.relativePath == "Nested/file" }), in: again, progress: { _ in }) }
    }

    @Test func sourceChangeDuringPairAndInvalidHashProviderNeverPublishSame() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        let left = try f.file("file", "abc", left: true); try f.file("file", "abc", left: false)
        let service = FolderCompareService()
        let snapshot = try await service.compare(f.left, f.right, progress: { _ in }); let row = try #require(snapshot.rows.first)
        await #expect(throws: (any Error).self) {
            try await service.hash(row, in: snapshot) { progress in
                if progress.message.hasPrefix("SHA-256 right"), progress.hash?.completedBytes == 0 { try? Data("xyz".utf8).write(to: left) }
            }
        }
        let fresh = try await service.compare(f.left, f.right, progress: { _ in })
        await #expect(throws: FolderCompareFailure.self) {
            try await FolderCompareService(hasher: CountingCompareHash()).hash(try #require(fresh.rows.first), in: fresh, progress: { _ in })
        }
    }

    @Test func cancelBeforeScanAndDuringHashPreservesOriginalBytesAndMetadata() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        let left = try f.file("file", "abc", left: true); try f.file("file", "abc", left: false)
        let before = try FileManager.default.attributesOfItem(atPath: left.path)
        let service = FolderCompareService()
        let cancelled = Task { withUnsafeCurrentTask { $0?.cancel() }; return try await service.compare(f.left, f.right, progress: { _ in }) }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        let result = try await service.compare(f.left, f.right, progress: { _ in }); let row = try #require(result.rows.first)
        let hash = Task { try await service.hash(row, in: result) { _ in withUnsafeCurrentTask { $0?.cancel() } } }
        await #expect(throws: CancellationError.self) { try await hash.value }
        let after = try FileManager.default.attributesOfItem(atPath: left.path)
        #expect(try Data(contentsOf: left) == Data("abc".utf8))
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        #expect(before[.systemFileNumber] as? NSNumber == after[.systemFileNumber] as? NSNumber)
    }

    @Test func tenThousandFilesAreComparedWithoutContentHashing() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        for index in 0..<10_000 { try Data().write(to: f.left.appendingPathComponent("file-\(index)")) }
        let hasher = CountingCompareHash(); let clock = ContinuousClock(); let start = clock.now
        let result = try await FolderCompareService(hasher: hasher).compare(f.left, f.right, progress: { _ in })
        #expect(result.rows.count == 10_000 && result.rows.allSatisfy { $0.status == .onlyLeft })
        #expect(await hasher.calls == 0)
        print("Phase11: 10,000-entry metadata comparison: \(start.duration(to: clock.now))")
    }
}

@MainActor
struct FolderCompareViewModelTests {
    @Test func metadataAndExplicitHashKeepReadOnlyResultsAndFilters() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        try f.file("file", "abc", left: true); try f.file("file", "abcd", left: false)
        let model = FolderCompareViewModel(access: CompareAccess())
        model.setRoot(f.left, left: true); model.setRoot(f.right, left: false); model.compare()
        await settled(model)
        #expect(model.rows.count == 1 && model.rows[0].status == .different && model.rows[0].leftSHA256 == nil)
        model.filter = .onlyLeft; #expect(model.visibleRows.isEmpty)
        model.filter = .different; model.hash(differences: true); await settled(model)
        #expect(model.rows[0].status == .different && model.rows[0].leftSHA256 != nil)
        #expect(model.failure == nil)
    }

    @Test func cancelledOrSupersededProviderCannotReplaceNewResults() async throws {
        let service = HeldComparison(); let model = FolderCompareViewModel(service: service, access: CompareAccess())
        let left = URL(fileURLWithPath: "/synthetic/left"), right = URL(fileURLWithPath: "/synthetic/right")
        model.setRoot(left, left: true); model.setRoot(right, left: false); model.compare()
        await until { await service.started == 1 }; model.cancel()
        model.setRoot(URL(fileURLWithPath: "/synthetic/new"), left: true); model.compare()
        await until { await service.started == 2 }
        await service.release(1); await settled(model)
        #expect(model.comparison?.leftRoot.path == "/synthetic/new")
        await service.release(0); await Task.yield()
        #expect(model.comparison?.leftRoot.path == "/synthetic/new" && !model.isBusy)
    }

    @Test func chooserCancellationRetainsResultsAndUnmountInvalidatesSnapshot() async throws {
        let f = try CompareFixture(); defer { f.remove() }; try f.file("file", "abc", left: true)
        let model = FolderCompareViewModel(access: CompareAccess()); model.setRoot(f.left, left: true); model.setRoot(f.right, left: false)
        model.compare(); await settled(model); await model.choose(left: true)
        #expect(model.rows.count == 1 && model.leftRoot == f.left)
        model.storageDidUnmount(f.root)
        #expect(model.comparison == nil && model.failure?.contains("disconnected") == true)
    }

    @Test func comparisonSheetOwnsWindowAdmissionAndPreservesExistingArchive() async throws {
        let f = try CompareFixture(); defer { f.remove() }
        let model = WorkspaceViewModel(store: WorkspaceStore(url: f.root.appendingPathComponent("state.json")))
        await model.start(); #expect(model.canManage)
        model.openComparison()
        #expect(model.comparison != nil && model.hasPendingFileDialog && !model.canClose && !model.canManage)
        #expect(model.library.hasPendingInteraction && model.library.makeWindow() == nil)
        model.closeComparison(); #expect(model.canClose && !model.hasPendingFileDialog)
        #expect(await model.flush())
    }
    private func settled(_ model: FolderCompareViewModel) async { await until { !model.isBusy } }
    private func until(_ condition: () async -> Bool) async {
        for _ in 0..<500 { if await condition() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        Issue.record("Comparison did not settle")
    }
}

private actor CountingCompareHash: HashProviding {
    var calls = 0
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        calls += 1; return FileHash(algorithm: .sha256, hex: "invalid", byteCount: 0, calculatedAt: Date())
    }
}
private actor HeldComparison: FolderComparing {
    var started = 0
    private var continuations: [Int: CheckedContinuation<FolderComparison, Never>] = [:]
    private var roots: [Int: (URL, URL)] = [:]
    func compare(_ left: URL, _ right: URL, progress: @escaping @Sendable (FolderCompareProgress) async -> Void) async throws -> FolderComparison {
        let id = started; started += 1; roots[id] = (left, right)
        return await withCheckedContinuation { continuations[id] = $0 }
    }
    func release(_ id: Int) { if let roots = roots[id] { continuations.removeValue(forKey: id)?.resume(returning: FolderComparison(leftRoot: roots.0, rightRoot: roots.1, scannedAt: Date(), rows: [])) } }
    func hash(_ row: FolderCompareRow, in comparison: FolderComparison, progress: @escaping @Sendable (FolderCompareProgress) async -> Void) async throws -> FolderCompareRow { row }
}
@MainActor
private final class CompareAccess: FolderAccessProviding {
    var homeDirectory: URL? { nil }
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
}
private struct CompareFixture: Sendable {
    let root: URL
    var left: URL { root.appendingPathComponent("Left") }
    var right: URL { root.appendingPathComponent("Right") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderCompare-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: right, withIntermediateDirectories: true)
    }
    @discardableResult func file(_ name: String, _ contents: String, left: Bool) throws -> URL {
        let url = (left ? self.left : right).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: url.path)
        return url
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
