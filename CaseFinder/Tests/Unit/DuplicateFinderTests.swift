import Darwin
import Foundation
import Testing
@testable import CaseFinder

struct DuplicateFinderTests {
    @Test func candidatesUseLiteralNameAndSizeWithoutReadingContents() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        try f.file("A/same.txt", "abc"); try f.file("B/same.txt", "xyz")
        try f.file("C/same.txt", "longer"); try f.file("D/SAME.txt", "abc")
        try f.file(".hidden/x", "hidden"); try f.file("Package.app/x", "hidden")
        let hash = DuplicateHashSpy(); let result = try await DuplicateFinderService(hasher: hash).find(in: f.root, mode: .candidates, progress: { _ in })
        #expect(result.groups.count == 2 && result.filesHashed == 0 && result.filesScanned == 6)
        #expect(result.groups.allSatisfy { $0.sha256 == nil })
        #expect(Set(result.groups.flatMap(\.files).map(\.relativePath)) == ["A/same.txt","B/same.txt",".hidden/x","Package.app/x"])
        #expect(await hash.calls == 0)
    }

    @Test func exactFindsDifferentNamesAndRejectsEqualSizedDifferentContents() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        try f.file("A/one", "abc"); try f.file("B/renamed", "abc"); try f.file("C/one", "xyz"); try f.file("unique", "longer")
        let hash = DuplicateHashSpy(real: true)
        let result = try await DuplicateFinderService(hasher: hash).find(in: f.root, mode: .exact, progress: { _ in })
        #expect(result.groups.count == 1 && result.filesHashed == 3)
        #expect(result.groups[0].files.map(\.relativePath) == ["A/one","B/renamed"])
        #expect(result.groups[0].sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(await hash.calls == 3)
    }

    @Test func hardLinkAliasesAreNotCountedAsIndependentCopies() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        let a = try f.file("A/file", "abc"); try f.file("B/copy", "abc")
        let alias = f.root.appendingPathComponent("alias")
        #expect(link(a.path, alias.path) == 0)
        let hash = DuplicateHashSpy(real: true)
        let result = try await DuplicateFinderService(hasher: hash).find(in: f.root, mode: .exact, progress: { _ in })
        #expect(result.filesScanned == 3 && result.aliasesOmitted == 1 && result.filesHashed == 2)
        #expect(result.groups.count == 1 && result.groups[0].files.count == 2)
        #expect(await hash.calls == 2)
        try FileManager.default.removeItem(at: f.root.appendingPathComponent("B/copy"))
        let aliasesOnly = try await DuplicateFinderService().find(in: f.root, mode: .exact, progress: { _ in })
        #expect(aliasesOnly.groups.isEmpty && aliasesOnly.filesHashed == 0)
    }

    @Test func symlinksAndFifoAreNotFollowedOrOpenedAndInvalidRootsFail() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        let outside = try f.file("Outside/file", "abc")
        let scan = f.root.appendingPathComponent("Scan"); try FileManager.default.createDirectory(at: scan, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: scan.appendingPathComponent("link"), withDestinationURL: outside.deletingLastPathComponent())
        #expect(mkfifo(scan.appendingPathComponent("fifo").path, 0o600) == 0)
        let service = DuplicateFinderService()
        let result = try await service.find(in: scan, mode: .exact, progress: { _ in })
        #expect(result.groups.isEmpty && result.filesScanned == 0 && result.nonregularOmitted == 2)
        for root in [scan.appendingPathComponent("link"), scan.appendingPathComponent("missing")] {
            await #expect(throws: (any Error).self) { try await service.find(in: root, mode: .candidates, progress: { _ in }) }
        }
    }

    @Test func earlySourceChangedWhileLaterFileHashesInvalidatesWholeScan() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        let a = try f.file("a", "abc"); try f.file("b", "abc")
        await #expect(throws: (any Error).self) {
            try await DuplicateFinderService().find(in: f.root, mode: .exact) { value in
                if value.message == "SHA-256: b", value.hash?.completedBytes == 0 { try? Data("xyz".utf8).write(to: a) }
            }
        }
    }

    @Test func substitutedAncestorCannotPublishExactGroup() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        try f.file("A/a", "abc"); try f.file("b", "abc")
        let old = f.root.appendingPathComponent("A"), moved = f.root.appendingPathComponent("Moved")
        await #expect(throws: (any Error).self) {
            try await DuplicateFinderService().find(in: f.root, mode: .exact) { value in
                if value.message == "SHA-256: A/a", value.hash?.completedBytes == 0 {
                    try? FileManager.default.moveItem(at: old, to: moved)
                    try? FileManager.default.createSymbolicLink(at: old, withDestinationURL: moved)
                }
            }
        }
    }

    @Test func invalidDigestAndProviderReadFailureNeverPublishMatches() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }; try f.file("a", "abc"); try f.file("b", "abc")
        await #expect(throws: DuplicateScanFailure.self) { try await DuplicateFinderService(hasher: DuplicateHashSpy()).find(in: f.root, mode: .exact, progress: { _ in }) }
        await #expect(throws: (any Error).self) { try await DuplicateFinderService(hasher: UnreadableDuplicateHash()).find(in: f.root, mode: .exact, progress: { _ in }) }
    }

    @Test func cancellationBeforeScanAndDuringHashPreservesSource() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }; let a = try f.file("a", "abc"); try f.file("b", "abc")
        let before = try FileManager.default.attributesOfItem(atPath: a.path)
        let service = DuplicateFinderService()
        let beforeScan = Task { withUnsafeCurrentTask { $0?.cancel() }; return try await service.find(in: f.root, mode: .candidates, progress: { _ in }) }
        await #expect(throws: CancellationError.self) { try await beforeScan.value }
        let during = Task { try await service.find(in: f.root, mode: .exact) { value in
            if value.hash != nil { withUnsafeCurrentTask { $0?.cancel() } }
        } }
        await #expect(throws: CancellationError.self) { try await during.value }
        let after = try FileManager.default.attributesOfItem(atPath: a.path)
        #expect(try Data(contentsOf: a) == Data("abc".utf8))
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        #expect(before[.systemFileNumber] as? NSNumber == after[.systemFileNumber] as? NSNumber)
    }

    @Test func emptyFilesHaveRealSHA256AndUniqueSizesNeedNoReads() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }; try f.file("a", ""); try f.file("b", ""); try f.file("single", "single")
        let hash = DuplicateHashSpy(real: true)
        let result = try await DuplicateFinderService(hasher: hash).find(in: f.root, mode: .exact, progress: { _ in })
        #expect(result.filesHashed == 2 && result.groups.count == 1)
        #expect(result.groups[0].sha256 == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(await hash.calls == 2)
    }

    @Test func tenThousandCandidateFilesNeedNoContentHash() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        for index in 0..<10_000 { try Data().write(to: f.root.appendingPathComponent("file-\(index)")) }
        let hash = DuplicateHashSpy(); let clock = ContinuousClock(); let start = clock.now
        let result = try await DuplicateFinderService(hasher: hash).find(in: f.root, mode: .candidates, progress: { _ in })
        #expect(result.filesScanned == 10_000 && result.groups.isEmpty && result.filesHashed == 0)
        #expect(await hash.calls == 0)
        print("Phase12: 10,000-file candidate detection: \(start.duration(to: clock.now))")
    }
}

@MainActor
struct DuplicateFinderViewModelTests {
    @Test func explicitModesResetResultsAndNeverAutoSelectFiles() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }; try f.file("A/file", "abc"); try f.file("B/file", "xyz"); try f.file("C/renamed", "abc")
        let model = DuplicateFinderViewModel(access: DuplicateAccess()); model.setRoot(f.root)
        #expect(model.result == nil && model.canFind); model.find(); await settled(model)
        #expect(model.result?.groups.count == 1 && model.selection.isEmpty && model.result?.filesHashed == 0)
        model.selection = [try #require(model.rows.first).id]; await model.choose()
        #expect(model.root == f.root && model.selection.count == 1)
        model.mode = .exact; #expect(model.result == nil && model.rows.isEmpty && model.selection.isEmpty && !model.isBusy)
        model.find(); await settled(model)
        #expect(model.result?.groups.count == 1 && model.selection.isEmpty && model.rows.allSatisfy { $0.sha256 != nil })
    }

    @Test func ignoredCancellationCannotReplaceNewRootOrMode() async throws {
        let service = HeldDuplicateScan(); let model = DuplicateFinderViewModel(service: service, access: DuplicateAccess())
        model.setRoot(URL(fileURLWithPath: "/synthetic/old")); model.find(); await until { await service.started == 1 }
        model.cancel(); model.setRoot(URL(fileURLWithPath: "/synthetic/new")); model.mode = .exact; model.find()
        await until { await service.started == 2 }; await service.release(1); await settled(model)
        #expect(model.result?.root.path == "/synthetic/new" && model.result?.mode == .exact)
        await service.release(0); await Task.yield()
        #expect(model.result?.root.path == "/synthetic/new" && !model.isBusy)
    }

    @Test func failureAndUnmountClearClaimsAndRequireExplicitRetry() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }; try f.file("A/file", "abc"); try f.file("B/file", "abc")
        let model = DuplicateFinderViewModel(access: DuplicateAccess()); model.setRoot(f.root); model.find(); await settled(model)
        #expect(model.result?.groups.count == 1); model.storageDidUnmount(f.root)
        #expect(model.result == nil && model.rows.isEmpty && model.failure?.contains("disconnected") == true && !model.isBusy)
        model.find(); await settled(model); #expect(model.result != nil)
        model.storageDidUnmount(f.root.appendingPathComponent("nested-volume"))
        #expect(model.result == nil && !model.isBusy)
        model.setRoot(f.root.appendingPathComponent("missing")); model.find(); await settled(model)
        #expect(model.result == nil && model.failure != nil && model.selection.isEmpty)
    }

    @Test func duplicateReviewOwnsModalAdmissionWithoutChangingComparison() async throws {
        let f = try DuplicateFixture(); defer { f.remove() }
        let model = WorkspaceViewModel(store: WorkspaceStore(url: f.root.appendingPathComponent("state.json"))); await model.start()
        model.openDuplicateFinder()
        #expect(model.duplicateFinder != nil && model.hasPendingFileDialog && !model.canClose && !model.canManage)
        #expect(model.library.hasPendingInteraction && model.library.makeWindow() == nil)
        model.openComparison(); #expect(model.comparison == nil)
        model.closeDuplicateFinder(); #expect(model.canClose && model.canManage)
        model.openComparison(); model.openDuplicateFinder(); #expect(model.comparison != nil && model.duplicateFinder == nil)
        model.closeComparison(); #expect(await model.flush())
    }
    private func settled(_ model: DuplicateFinderViewModel) async { await until { !model.isBusy } }
    private func until(_ condition: () async -> Bool) async {
        for _ in 0..<500 { if await condition() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        Issue.record("Duplicate scan did not settle")
    }
}

private actor DuplicateHashSpy: HashProviding {
    var calls = 0
    let real: Bool
    init(real: Bool = false) { self.real = real }
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        calls += 1
        if real { return try await HashService().hash(url, algorithm: algorithm, progress: progress) }
        return FileHash(algorithm: .sha256, hex: "invalid", byteCount: 0, calculatedAt: Date())
    }
}
private actor UnreadableDuplicateHash: HashProviding {
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash { throw CocoaError(.fileReadNoPermission) }
}
private actor HeldDuplicateScan: DuplicateFinding {
    var started = 0
    private var pending: [Int: CheckedContinuation<DuplicateScan, Never>] = [:]
    private var inputs: [Int: (URL, DuplicateDetectionMode)] = [:]
    func find(in root: URL, mode: DuplicateDetectionMode, progress: @escaping @Sendable (DuplicateScanProgress) async -> Void) async throws -> DuplicateScan {
        let id = started; started += 1; inputs[id] = (root, mode)
        return await withCheckedContinuation { pending[id] = $0 }
    }
    func release(_ id: Int) {
        if let (root, mode) = inputs[id] { pending.removeValue(forKey: id)?.resume(returning: DuplicateScan(root: root, mode: mode, completedAt: Date(), filesScanned: 0, aliasesOmitted: 0, nonregularOmitted: 0, filesHashed: 0, groups: [])) }
    }
}
@MainActor
private final class DuplicateAccess: FolderAccessProviding {
    var homeDirectory: URL? { nil }
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
}
private struct DuplicateFixture: Sendable {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderDuplicates-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    @discardableResult func file(_ name: String, _ contents: String) throws -> URL {
        let url = root.appendingPathComponent(name); try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url); return url
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
