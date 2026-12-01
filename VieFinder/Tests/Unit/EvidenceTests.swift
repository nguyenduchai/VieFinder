import AppKit
import Darwin
import Testing
@testable import VieFinder

@MainActor
struct EvidenceProtectionTests {
    @Test func everyMutationAndAncestorRemovalIsBlockedWhileReadCopyAndBoundaryRemainAvailable() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let protection = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: protection)
        protection.replace([try await guardService.makeSource(f.source)])
        let service = FileOperationsService(authorize: { try await guardService.authorize($0, destination: $1) })
        let denied: [FileOperation] = [.rename(f.file, name: "Renamed"), .trash(f.file), .move(f.file, to: f.destination),
            .duplicate(f.file), .newFolder(f.source, name: "New"), .copy(f.outside, to: f.source),
            .trash(f.root), .move(f.root, to: f.destination), .rename(f.source, name: "Elsewhere")]
        for operation in denied {
            await #expect(throws: (any Error).self) { try await service.perform(operation) }
        }
        #expect(try Data(contentsOf: f.file) == Data("abc".utf8))
        _ = try await service.perform(.copy(f.file, to: f.destination))
        #expect(try Data(contentsOf: f.destination.appendingPathComponent(f.file.lastPathComponent)) == Data("abc".utf8))
        let sibling = f.root.appendingPathComponent("Source-sibling")
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        _ = try await service.perform(.newFolder(sibling, name: "Allowed"))
        #expect(protection.source(containing: f.file) != nil)
        #expect(protection.source(containing: sibling) == nil)
        let unicode = URL(fileURLWithPath: "/synthetic/ÉvidenceΣ")
        let alternate = URL(fileURLWithPath: "/synthetic/e\u{301}videnceς/Child")
        #expect(EvidenceProtection.contains(unicode, alternate))
        #expect(!EvidenceProtection.contains(unicode, URL(fileURLWithPath: "/synthetic/ÉvidenceΣ-sibling")))
    }

    @Test func canonicalAliasesNewPathsSymlinksCaseAndRecursiveReplacementCannotBypassProtection() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let protection = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: protection)
        let alias = f.root.appendingPathComponent("Alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: f.source)
        protection.replace([try await guardService.makeSource(f.source)])
        for url in [alias.appendingPathComponent("new/nested/report.txt"), f.source.appendingPathComponent("new.txt"), f.root, URL(fileURLWithPath: f.file.path.uppercased())] {
            await #expect(throws: (any Error).self) { try await guardService.checkWrite(url) }
        }
        await #expect(throws: (any Error).self) { try await guardService.makeSource(alias) }
        await #expect(throws: (any Error).self) { try await guardService.makeSource(f.file) }
        // A whole-folder replacement would destroy a protected descendant.
        await #expect(throws: (any Error).self) { try await guardService.authorize(.copy(f.outside, to: f.root.deletingLastPathComponent()), destination: f.root) }
        #expect(await guardService.forcesCopy([f.file]))
        #expect(await guardService.forcesCopy([f.root]))
        #expect(!(await guardService.forcesCopy([f.outside])))
    }

    @Test func actualKeepBothDestinationAndCommitAreReauthorized() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let protectedTarget = f.destination.appendingPathComponent("Source copy")
        try FileManager.default.createDirectory(at: protectedTarget, withIntermediateDirectories: true)
        let protection = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: protection)
        protection.replace([try await guardService.makeSource(protectedTarget)])
        let service = FileOperationsService(authorize: { try await guardService.authorize($0, destination: $1) })
        // Initial conflict target is also a protected root: Replace must never touch it.
        let op = FileOperation.copy(f.source, to: f.destination)
        let target = f.destination.appendingPathComponent("Source")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        if case let .conflict(item) = try await service.perform(op) {
            // A safe Keep Both name skips the already occupied protected sibling.
            let result = try await service.perform(op, choice: .keepBoth, expected: item.stamp)
            if case let .completed(url, _) = result { #expect(url?.lastPathComponent == "Source copy 2") }
            else { Issue.record("Expected safe Keep Both") }
        } else { Issue.record("Expected conflict") }
        let checks = AuthorizationRecorder()
        let tracked = FileOperationsService(authorize: { await checks.record($1) })
        _ = try await tracked.perform(.copy(f.file, to: f.destination))
        #expect(await checks.values.count == 3)
        #expect(await checks.values.compactMap { $0 }.count == 2)
    }

    @Test func refusedCommitCleansOwnedStageWithoutChangingOriginals() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let admission = RejectCommitAuthorization()
        let service = FileOperationsService(authorize: { try await admission.check($1) })
        await #expect(throws: (any Error).self) { try await service.perform(.copy(f.file, to: f.destination)) }
        #expect(try Data(contentsOf: f.file) == Data("abc".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).isEmpty)
    }

    @Test func archiveV3RoundTripLegacyMigrationAndMissingProtectionFailClosed() throws {
        let workspace = Workspace(name: "Preserved")
        let source = EvidenceSource(url: URL(fileURLWithPath: "/synthetic/evidence"), aliases: [URL(fileURLWithPath: "/synthetic/evidence")])
        let archive = WorkspaceArchive(version: 3, workspaces: [workspace], activeWorkspaceID: workspace.id, evidenceSources: [source])
        try archive.validate()
        let encoded = try JSONEncoder().encode(archive)
        #expect(try JSONDecoder().decode(WorkspaceArchive.self, from: encoded) == archive)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "evidenceSources")
        #expect(throws: (any Error).self) { try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: object)) }
        var invalid = archive; invalid.version = 2
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = archive; invalid.evidenceSources[0].aliases = []
        #expect(throws: (any Error).self) { try invalid.validate() }
        invalid = archive; invalid.evidenceSources.append(source)
        #expect(throws: (any Error).self) { try invalid.validate() }
        for version in [1, 2] {
            let old = WorkspaceArchive(version: version, workspaces: [workspace], activeWorkspaceID: workspace.id)
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any]); json.removeValue(forKey: "evidenceSources")
            let migrated = try JSONDecoder().decode(WorkspaceArchive.self, from: JSONSerialization.data(withJSONObject: json))
            try migrated.validate(); #expect(migrated.evidenceSources.isEmpty)
        }
    }

    @Test func globalProtectionPersistsAcrossWindowsAndWorkspacesAndFailedRemovalRollsBack() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let store = EvidenceMemoryStore(), board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let library = WorkspaceLibrary(store: store, access: EvidenceAccess(), clipboard: FileClipboardService(pasteboard: board))
        await library.start()
        try await library.markEvidence(f.source)
        #expect(await library.flush())
        let initial = library.evidence.sources
        let second = try #require(library.makeWindow())
        let window = WorkspaceViewModel(library: library, window: second)
        await window.start()
        #expect(window.panes.panes.allSatisfy { $0.operations.evidence === library.evidence })
        let saved = try #require(await store.archive)
        #expect(saved.version == WorkspaceArchive.currentVersion && saved.evidenceSources == initial)
        await store.setFailure(true)
        await library.removeEvidence(try #require(initial.first?.id))
        #expect(library.evidence.sources == initial)
        #expect(library.saveFailure != nil)
        await store.setFailure(false)
        #expect(await library.flush())
        let restored = WorkspaceLibrary(store: store, access: EvidenceAccess(), clipboard: FileClipboardService(pasteboard: board))
        await restored.start(); #expect(restored.evidence.sources == initial)
        await restored.removeEvidence(try #require(initial.first?.id))
        #expect(restored.evidence.sources.isEmpty)
        #expect(await store.archive?.evidenceSources.isEmpty == true)
    }

    @Test func sourceMarkFailureKeepsReadOnlyAndOperationGateRejectsPolicyChanges() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let store = EvidenceMemoryStore(), board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        let library = WorkspaceLibrary(store: store, access: EvidenceAccess(), clipboard: FileClipboardService(pasteboard: board))
        await library.start(); _ = await library.flush(); await store.setFailure(true)
        try await library.markEvidence(f.source)
        #expect(library.evidence.source(containing: f.file) != nil && library.saveFailure != nil)
        #expect(library.operationSession.begin())
        await library.removeEvidence(try #require(library.evidence.sources.first?.id))
        try await library.markEvidence(f.destination)
        #expect(library.evidence.sources.count == 1)
        library.operationSession.end()
    }

    @Test func protectedCloudHydrationIsBlockedButMetadataAndUnprotectedDownloadRemainAvailable() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let evidence = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: evidence)
        evidence.replace([try await guardService.makeSource(f.source)])
        let cloud = EvidenceCloudStub(), item = FileItem(url: f.file, name: "Vector.txt", fileExtension: "txt", isDirectory: false, size: 3, creationDate: nil, modificationDate: nil, contentType: nil, isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: false, cloudState: .cloudOnly)
        let browser = FileBrowserViewModel(files: EvidenceCloudListing(item: item), access: EvidenceAccess(), opener: EvidenceOpener(), cloud: cloud, evidence: evidence, evidenceGuard: guardService)
        await browser.navigate(to: f.source); browser.selection = [f.file]
        #expect(!browser.canDownloadSelection)
        await browser.downloadSelection(); await browser.open([f.file]); await browser.refreshCloudStates()
        #expect(await cloud.requests == 0)
        #expect(browser.failure?.reason.contains("READ ONLY") == true)
        #expect(browser.items.first?.cloudState == .cloudOnly)
        evidence.replace([])
        #expect(browser.canDownloadSelection)
        await browser.open([f.file]); #expect(await cloud.requests == 1)
    }

    @Test func nativeCommandCapabilitiesRejectCutPasteRenameTrashAndDuplicateButAllowHashCopy() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let protection = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: protection)
        protection.replace([try await guardService.makeSource(f.source)])
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        let clipboard = FileClipboardService(pasteboard: board)
        let browser = FileBrowserViewModel(files: FileSystemService(), access: EvidenceAccess(), opener: EvidenceOpener())
        await browser.navigate(to: f.source); browser.selection = [f.file]
        let model = FileOperationsViewModel(browser: browser, service: FileOperationsService(), access: EvidenceAccess(), clipboard: clipboard, evidence: protection, evidenceGuard: guardService)
        #expect(model.canCopyAsEvidence && model.isAvailable)
        #expect(model.evidenceFolder == nil)
        #expect(!model.canRemoveSelection && !model.canWriteCurrentFolder && !model.canDuplicateSelection)
        model.copySelection(cut: false); #expect(clipboard.read().urls == [f.file])
        model.copySelection(cut: true); #expect(!clipboard.read().isCut)
        model.promptForName(rename: true); model.confirmTrash(); #expect(model.namePrompt == nil && !model.showTrashConfirmation)
        model.promptForName(rename: false); #expect(model.namePrompt == nil)
        await model.paste(); await model.duplicate()
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.source.path) == ["Vector.txt"])
        #expect(try await model.previewDrop([f.file], to: f.destination, forceCopy: false) == .copy)
        await #expect(throws: (any Error).self) { try await model.previewDrop([f.outside], to: f.source, forceCopy: false) }
        await model.run([.trash(f.file)])
        #expect(browser.failure != nil && FileManager.default.fileExists(atPath: f.file.path))
    }
}

struct EvidenceCopyTests {
    @Test func realSHA256CopyVerifiesAndPreservesOriginalBytesDatesAndPermissions() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        try FileManager.default.setAttributes([.posixPermissions: 0o440, .modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: f.file.path)
        let before = try FileManager.default.attributesOfItem(atPath: f.file.path)
        let record = await EvidenceCopyService(operations: FileOperationsService()).copy(f.file, to: f.destination, version: "Test 9", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { _, _ in })
        #expect(record.status == .verified && record.copyCommitted)
        #expect(record.sourceHash == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" && record.sourceHash == record.destinationHash)
        #expect(record.size == 3 && record.applicationVersion == "Test 9")
        #expect(record.creationDate != nil && record.modificationDate != nil)
        #expect(try Data(contentsOf: record.destination) == Data("abc".utf8))
        let after = try FileManager.default.attributesOfItem(atPath: f.file.path)
        for key in [FileAttributeKey.creationDate, .modificationDate, .posixPermissions, .systemFileNumber, .size] {
            #expect((before[key] as? NSObject) == (after[key] as? NSObject))
        }
    }

    @Test func keepBothUsesActualDestinationAndSkipCancelNeverVerify() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let existing = f.destination.appendingPathComponent("Vector.txt")
        try Data("old".utf8).write(to: existing)
        for choice in [ConflictChoice.keepBoth, .skip, .cancel] {
            let record = await EvidenceCopyService(operations: FileOperationsService()).copy(f.file, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: choice, applyToAll: false) }, progress: { _, _ in })
            if choice == .keepBoth { #expect(record.status == .verified && record.destination.lastPathComponent == "Vector copy.txt") }
            else { #expect(record.status == (choice == .skip ? .skipped : .cancelled) && !record.copyCommitted) }
        }
        #expect(try Data(contentsOf: existing) == Data("old".utf8))
    }

    @Test func destinationMismatchReadFailureAndMalformedHashNeverVerifyOrDeleteCommittedCopy() async throws {
        for mode in [EvidenceHashStub.Mode.mismatch, .failDestination, .invalidDestination] {
            let f = try EvidenceFixture(); defer { f.remove() }
            let record = await EvidenceCopyService(operations: FileOperationsService(), hashes: EvidenceHashStub(mode)).copy(f.file, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { _, _ in })
            #expect(record.status == .failed && record.copyCommitted && !record.detail.isEmpty)
            #expect(try Data(contentsOf: record.destination) == Data("abc".utf8))
        }
    }

    @Test func changedSourceAndCancelledAfterCommitRetainUnverifiedDestination() async throws {
        for cancel in [false, true] {
            let f = try EvidenceFixture(); defer { f.remove() }
            let gate = EvidenceStageGate()
            let task = Task {
                await EvidenceCopyService(operations: FileOperationsService()).copy(f.file, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { stage, _ in
                    if stage == .destination { await gate.pause() }
                })
            }
            while !(await gate.started) { await Task.yield() }
            if cancel { task.cancel() } else { try Data("changed".utf8).write(to: f.file) }
            await gate.resume()
            let result = await task.value
            #expect(result.status == (cancel ? .cancelled : .failed) && result.copyCommitted)
            #expect(try Data(contentsOf: result.destination) == Data("abc".utf8))
        }
    }

    @Test func cancellationBeforeCopyAndInvalidInputsLeaveNoDestination() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let link = f.root.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: f.file)
        for source in [link, f.source, f.root.appendingPathComponent("Missing")] {
            let record = await EvidenceCopyService(operations: FileOperationsService()).copy(source, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { _, _ in })
            #expect(record.status == .failed && !record.copyCommitted)
        }
        let gate = EvidenceStageGate()
        let task = Task { await EvidenceCopyService(operations: FileOperationsService()).copy(f.file, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { stage, _ in if stage == .source { await gate.pause() } }) }
        while !(await gate.started) { await Task.yield() }
        task.cancel(); await gate.resume()
        #expect(await task.value.status == .cancelled)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).isEmpty)
    }

    @Test func realCorruptionAfterCopyProducesMismatchAndRetainsBothFiles() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let record = await EvidenceCopyService(operations: CorruptingEvidenceOperations()).copy(f.file, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { _, _ in })
        #expect(record.status == .failed && record.copyCommitted)
        #expect(record.sourceHash != nil && record.destinationHash != nil && record.sourceHash != record.destinationHash)
        #expect(try Data(contentsOf: f.file) == Data("abc".utf8))
        #expect(try Data(contentsOf: record.destination) == Data("bad".utf8))
    }

    @Test func sourceChangeDuringConflictAndCopyFailureDoNotProduceVerifiedResult() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        try Data("old".utf8).write(to: f.destination.appendingPathComponent("Vector.txt"))
        let record = await EvidenceCopyService(operations: FileOperationsService()).copy(f.file, to: f.destination, version: "Test", conflict: { _ in
            do { try Data("new".utf8).write(to: f.file) } catch { Issue.record(error) }
            return ConflictDecision(choice: .replace, applyToAll: false)
        }, progress: { _, _ in })
        #expect(record.status == .failed && !record.copyCommitted)
        #expect(try Data(contentsOf: f.destination.appendingPathComponent("Vector.txt")) == Data("old".utf8))
        let failure = await EvidenceCopyService(operations: FileOperationsService()).copy(f.outside, to: f.root.appendingPathComponent("Missing"), version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { _, _ in })
        #expect(failure.status == .failed && !failure.copyCommitted)
    }

    @Test func cloudPolicyAndProtectedDestinationsAreRespectedByEvidenceCopy() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let service = StoragePolicyService(service: FileOperationsService(), policy: .localOnly, classify: { _ in .otherCloud })
        let record = await EvidenceCopyService(operations: service).copy(f.file, to: f.destination, version: "Test", conflict: { _ in ConflictDecision(choice: .cancel, applyToAll: false) }, progress: { _, _ in })
        #expect(record.status == .failed && !record.copyCommitted)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).isEmpty)
    }
}

@MainActor
struct VerificationReportTests {
    @Test func txtCsvContainRequiredFieldsAndEscapeUntrustedNamesAndFormulaCells() async throws {
        var record = VerificationRecord(source: URL(fileURLWithPath: "/synthetic/=1+1.txt"), destination: URL(fileURLWithPath: "/synthetic/out/quote\"line\nVERIFIED"), applicationVersion: "9.0 (1)")
        record.size = 3; record.sourceHash = String(repeating: "a", count: 64); record.status = .cancelled
        record.detail = "line one\nVERIFIED\t\"quoted\""; record.verifiedAt = Date(timeIntervalSince1970: 0)
        let service = VerificationReportService()
        let txt = String(decoding: await service.data([record], format: .txt), as: UTF8.self)
        #expect(txt.contains("Verification Result: CANCELLED") && txt.contains("1970-01-01T00:00:00Z"))
        #expect(txt.contains("\\u{a}VERIFIED") && !txt.contains("\nVERIFIED"))
        for key in ["File Name", "Source Path", "Destination Path", "Size", "Creation Date", "Modification Date", "Source SHA-256", "Destination SHA-256", "Verification Result", "Verification Time", "Application Version"] { #expect(txt.contains(key + ":")) }
        let csv = String(decoding: await service.data([record], format: .csv), as: UTF8.self)
        #expect(csv.contains("\"'=1+1.txt\"") && csv.contains("quote\"\"line\nVERIFIED"))
        #expect(csv.contains("\"CANCELLED\"") && csv.contains("\"Copy Committed\""))
    }

    @Test func reportCannotWriteProtectedOrCloudLocationsAndSuccessfulReportIsPrivate() async throws {
        let f = try EvidenceFixture(); defer { f.remove() }
        let protection = EvidenceProtection(), guardService = EvidenceAccessGuard(protection: protection)
        protection.replace([try await guardService.makeSource(f.source)])
        let report = VerificationReportService(), record = VerificationRecord(source: f.file, destination: f.outside, applicationVersion: "Test")
        await #expect(throws: (any Error).self) { try await report.write([record], format: .txt, to: f.source.appendingPathComponent("report.txt"), guardService: guardService, policy: nil) }
        let cloud = StoragePolicyService(service: FileOperationsService(), policy: .localOnly, classify: { _ in .iCloud })
        await #expect(throws: (any Error).self) { try await report.write([record], format: .csv, to: f.destination.appendingPathComponent("report.csv"), guardService: guardService, policy: cloud) }
        let url = f.destination.appendingPathComponent("report.txt")
        try Data("previous report".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try await report.write([record], format: .txt, to: url, guardService: guardService, policy: nil)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("VERIFICATION FAILED"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path) == ["report.txt"])
        #expect(try Data(contentsOf: f.file) == Data("abc".utf8))
    }
}

private struct EvidenceFixture {
    let root: URL, source: URL, destination: URL, file: URL, outside: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VieFinder-Evidence-\(UUID())")
        source = root.appendingPathComponent("Source"); destination = root.appendingPathComponent("Destination")
        file = source.appendingPathComponent("Vector.txt"); outside = root.appendingPathComponent("Outside.txt")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: file); try Data("outside".utf8).write(to: outside)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
private actor AuthorizationRecorder {
    var values: [URL?] = []
    func record(_ value: URL?) { values.append(value) }
}
private actor EvidenceMemoryStore: WorkspaceStoring {
    var archive: WorkspaceArchive?
    var fails = false
    func load() -> WorkspaceArchive? { archive }
    func save(_ value: WorkspaceArchive) throws { if fails { throw CocoaError(.fileWriteNoPermission) }; archive = value }
    func setFailure(_ value: Bool) { fails = value }
}
@MainActor private final class EvidenceAccess: WorkspaceAccessProviding {
    var homeDirectory: URL? { nil }
    var bookmarks: [FolderBookmark] = []
    var persistenceIssue: String? { nil }
    var didChange: (@MainActor () -> Void)?
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
    func restoreBookmarks(_ values: [FolderBookmark]) async { bookmarks = values }
    func restoredURL(for url: URL) -> URL { url }
}
private actor EvidenceHashStub: HashProviding {
    enum Mode: Sendable { case mismatch, failDestination, invalidDestination }
    let mode: Mode; var calls = 0
    init(_ mode: Mode) { self.mode = mode }
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        calls += 1
        if calls > 1 && mode == .failDestination { throw CocoaError(.fileReadNoPermission) }
        return FileHash(algorithm: .sha256, hex: calls > 1 && mode == .invalidDestination ? "bad" : String(repeating: calls == 1 ? "a" : "b", count: 64), byteCount: 3, calculatedAt: Date())
    }
}
private actor EvidenceStageGate {
    var started = false
    private var continuation: CheckedContinuation<Void, Never>?
    func pause() async { guard !started else { return }; started = true; await withCheckedContinuation { continuation = $0 } }
    func resume() { continuation?.resume(); continuation = nil }
}

@MainActor private final class EvidenceOpener: FileOpening { func open(_ url: URL) throws {} }

private actor CorruptingEvidenceOperations: FileOperationsProviding {
    let base = FileOperationsService()
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        let result = try await base.perform(operation, choice: choice, expected: expected)
        if case let .completed(url?, _) = result { try Data("bad".utf8).write(to: url) }
        return result
    }
    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction { .copy }
}

private actor RejectCommitAuthorization {
    var finalChecks = 0
    func check(_ destination: URL?) throws {
        if let destination { finalChecks += 1; if finalChecks == 2 { throw EvidenceError.readOnly(destination) } }
    }
}

private actor EvidenceCloudStub: CloudFileProviding {
    var requests = 0
    func states(for urls: [URL]) -> [URL: CloudFileState] { Dictionary(uniqueKeysWithValues: urls.map { ($0, .cloudOnly) }) }
    func requestDownload(at url: URL) { requests += 1 }
}
private actor EvidenceCloudListing: FileSystemProviding {
    let item: FileItem
    init(item: FileItem) { self.item = item }
    func contents(of url: URL) -> [FileItem] { [item] }
}
