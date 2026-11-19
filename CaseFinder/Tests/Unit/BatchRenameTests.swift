import Darwin
import Foundation
import Testing
@testable import CaseFinder

struct BatchRenameTests {
    @Test func combiningMarksInExtensionsPreserveOriginalStemThroughApplyAndUndo() async throws {
        let f = try RenameFixture(); defer { f.remove() }
        let names = ["A.\u{0301}txt", "A\u{0301}.txt", "Việt.\u{0301}txt"]
        for name in names { try f.file(name) }
        let before = try f.inventory(), service = BatchRenameService()
        let preview = try await service.preview(try await f.items(), rules: f.rules)
        #expect(preview.canApply)
        for row in preview.rows { #expect(row.proposed == "new-" + row.original) }
        let applied = await service.apply(preview)
        #expect(applied.failure == nil)
        for name in names { #expect(f.exists("new-" + name) && !f.exists(name)) }
        let undo = await service.undo(try #require(applied.journal))
        #expect(undo.failure == nil && undo.journal == nil)
        #expect(try f.inventory() == before)
    }
    @Test func prefixSuffixCounterDateAndOriginalProduceDeterministicReviewWithoutWrites() async throws {
        let f = try RenameFixture(); defer { f.remove() }
        try f.file("IMG_0002.JPG"); try f.file("IMG_0001.JPG")
        let before = try f.inventory()
        var rules = BatchRenameRules(); rules.keepOriginal = false; rules.prefix = "Anh_hien_truong_"; rules.useCounter = true
        let preview = try await BatchRenameService().preview(Array(try await f.items().reversed()), rules: rules)
        #expect(preview.rows.map(\.original) == ["IMG_0001.JPG", "IMG_0002.JPG"])
        #expect(preview.rows.map(\.proposed) == ["Anh_hien_truong_001.JPG", "Anh_hien_truong_002.JPG"])
        #expect(try preview.canApply && f.inventory() == before)
        rules.keepOriginal = true; rules.find = "IMG"; rules.replacement = "Photo"; rules.suffix = "-final"; rules.prefix = "P-"; rules.dateSource = .modified
        let dated = try await BatchRenameService().preview(try await f.items(), rules: rules)
        #expect(dated.rows[0].proposed == "P-Photo_0001_2023-11-14_001-final.JPG")
        rules.dateSource = .today
        let today = try await BatchRenameService().preview(try await f.items(), rules: rules)
        #expect(today.rows[0].proposed.range(of: #"^P-Photo_0001_\d{4}-\d{2}-\d{2}_001-final\.JPG$"#, options: .regularExpression) != nil)
        #expect(try f.inventory() == before)
    }

    @Test func literalReplaceExtensionToggleFoldersPackagesAndDotFiles() async throws {
        let f = try RenameFixture(); defer { f.remove() }
        try f.file("A.B.txt"); try f.file(".hidden"); try f.directory("Folder.ext"); try f.directory("Example.app")
        var rules = BatchRenameRules(); rules.find = "."; rules.replacement = "_"; rules.suffix = "-x"
        let hidden = FileItem(url: f.url(".hidden"), name: ".hidden", fileExtension: nil, isDirectory: false, size: 8,
            creationDate: nil, modificationDate: nil, contentType: nil, isHidden: true, isPackage: false, isSymbolicLink: false, metadataUnavailable: false)
        let preview = try await BatchRenameService().preview(try await f.items() + [hidden], rules: rules)
        let names = Dictionary(uniqueKeysWithValues: preview.rows.map { ($0.original, $0.proposed) })
        #expect(names["A.B.txt"] == "A_B-x.txt" && names["Folder.ext"] == "Folder_ext-x")
        #expect(names["Example.app"] == "Example-x.app" && names[".hidden"] == "_hidden-x")
        rules.preserveExtension = false
        let whole = try await BatchRenameService().preview(try await f.items(), rules: rules)
        #expect(whole.rows.first { $0.original == "A.B.txt" }?.proposed == "A_B_txt-x")
    }

    @Test(arguments: ["", "/bad", ":bad", "\n", String(repeating: "é", count: 128)])
    func invalidNamesBlockWholePreview(_ prefix: String) async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        var rules = BatchRenameRules(); rules.keepOriginal = false; rules.prefix = prefix
        let preview = try await BatchRenameService().preview(try await f.items(), rules: rules)
        #expect(!preview.canApply && preview.rows[0].issue != nil)
        let result = await BatchRenameService().apply(preview)
        #expect(result.failure != nil && result.operations.isEmpty && f.exists("a"))
    }

    @Test func invalidCounterTextBoundsAndOverflowNeverReuseOldValues() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        for (start, step, width) in [("bad","1","3"),("-1","1","3"),("1","0","3"),("1","1","13"),(String(Int.max),"1","3")] {
            var rules = BatchRenameRules(); rules.useCounter = true; rules.counterStart = start; rules.counterStep = step; rules.counterWidth = width
            #expect(try await !BatchRenameService().preview(try await f.items(), rules: rules).canApply)
        }
    }

    @Test func existingTargetsSelectedCyclesAndCaseUnicodeCollisionsAreBlocked() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a.txt"); try f.file("b.txt"); try f.file("new-a.txt")
        let all = try await f.items(), selected = all.filter { $0.name != "new-a.txt" }
        var rules = BatchRenameRules(); rules.prefix = "new-"
        let occupied = try await BatchRenameService().preview(selected, rules: rules)
        #expect(!occupied.canApply && occupied.rows[0].issue != nil)
        rules.prefix = ""; rules.find = "a"; rules.replacement = "b"
        #expect(try await !BatchRenameService().preview(selected, rules: rules).canApply)
        rules.find = ""; rules.keepOriginal = false; rules.prefix = "same"
        let duplicates = try await BatchRenameService().preview(selected, rules: rules)
        #expect(duplicates.rows.allSatisfy { $0.issue != nil })
        rules.keepOriginal = true; rules.prefix = ""; rules.find = "a"; rules.replacement = "A"
        let caseOnly = try await BatchRenameService().preview(selected, rules: rules)
        #expect(!caseOnly.canApply && caseOnly.rows[0].issue?.contains("Case/normalization") == true)
    }

    @Test func unsupportedLinksSpecialItemsCloudAndMixedParentsFailReadOnly() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        try FileManager.default.createSymbolicLink(at: f.url("link"), withDestinationURL: f.url("a"))
        #expect(mkfifo(f.url("fifo").path, 0o600) == 0)
        let items = try await f.items(); let service = BatchRenameService()
        for name in ["link", "fifo"] {
            await #expect(throws: BatchRenameFailure.self) { try await service.preview(items.filter { $0.name == name }, rules: f.rules) }
        }
        var cloud = try #require(items.first { $0.name == "a" }); cloud.cloudState = .cloudOnly
        await #expect(throws: BatchRenameFailure.self) { try await service.preview([cloud], rules: f.rules) }
        await #expect(throws: BatchRenameFailure.self) { try await service.preview([], rules: f.rules) }
        let other = try RenameFixture(); defer { other.remove() }; try other.file("outside")
        let mixed = [try #require(items.first { $0.name == "a" })] + (try await other.items())
        await #expect(throws: BatchRenameFailure.self) { try await service.preview(mixed, rules: f.rules) }
        #expect(try Data(contentsOf: f.url("a")) == Data("original".utf8))
    }

    @Test func selectedHardLinkAliasesAreRejectedBeforeAnyRename() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        try FileManager.default.linkItem(at: f.url("a"), to: f.url("b"))
        let service = BatchRenameService(), preview = try await service.preview(try await f.items(), rules: f.rules)
        #expect(!preview.canApply && preview.rows.allSatisfy { $0.issue?.contains("hard-link") == true })
        #expect(await service.apply(preview).operations.isEmpty && f.exists("a") && f.exists("b"))
    }

    @Test func applyAndSessionUndoPreserveBytesModificationDateInodeModeAndDirectoryContents() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a.txt"); try f.file("b.txt"); try f.directory("Folder"); try f.file("Folder/child")
        let before = try f.inventory(), service = BatchRenameService()
        let preview = try await service.preview(try await f.items(), rules: f.rules)
        let applied = await service.apply(preview)
        let journal = try #require(applied.journal)
        #expect(applied.failure == nil && journal.entries.count == 3 && applied.operations.count == 3)
        #expect(f.exists("new-a.txt") && f.exists("new-Folder/child") && !f.exists("a.txt"))
        #expect(try f.inventory(removingPrefix: "new-") == before)
        let undone = await service.undo(journal)
        #expect(undone.failure == nil && undone.journal == nil && undone.operations.count == 3)
        #expect(try f.inventory() == before)
    }

    @Test func changedSourceFailsAllPreflightBeforeAnyMutation() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        let service = BatchRenameService(), preview = try await service.preview(try await f.items(), rules: f.rules)
        try Data("changed".utf8).write(to: f.url("b"))
        let result = await service.apply(preview)
        #expect(result.failure != nil && result.operations.isEmpty && result.journal == nil)
        #expect(f.exists("a") && f.exists("b") && !f.exists("new-a"))
    }

    @Test func replacedParentAndSubstitutedSourceAreRejected() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let service = BatchRenameService(), preview = try await service.preview(try await f.items(), rules: f.rules)
        try FileManager.default.moveItem(at: f.url("a"), to: f.url("old")); try f.file("a")
        #expect(await service.apply(preview).operations.isEmpty)
        let fresh = try await service.preview(try await f.items(), rules: f.rules)
        let moved = f.root.appendingPathExtension("moved"); defer { try? FileManager.default.removeItem(at: moved) }
        try FileManager.default.moveItem(at: f.root, to: moved); try FileManager.default.createSymbolicLink(at: f.root, withDestinationURL: moved)
        #expect(await service.apply(fresh).operations.isEmpty)
    }

    @Test func externalTargetAndSourceChangesDuringAuthorizationNeverOverwriteOrRenameReplacement() async throws {
        for changeSource in [false, true] {
            let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
            let probe = RenameProbe { count, _, _ in
                if count == 2 {
                    if changeSource { try FileManager.default.moveItem(at: f.url("a"), to: f.url("saved")); try f.file("a", "replacement") }
                    else { try f.file("new-a", "external") }
                }
            }
            let service = BatchRenameService(authorize: probe.authorize)
            let result = await service.apply(try await service.preview(try await f.items(), rules: f.rules))
            #expect(result.failure != nil && result.operations.isEmpty && f.exists("a"))
            #expect(try Data(contentsOf: f.url(changeSource ? "a" : "new-a")) == Data((changeSource ? "replacement" : "external").utf8))
        }
    }

    @Test func midBatchFailureRollsBackCompletedRenamesWithoutStaging() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        let before = try f.inventory(), probe = RenameProbe { count, _, _ in if count == 4 { throw BatchRenameFailure("Injected second-commit denial") } }
        let service = BatchRenameService(authorize: probe.authorize)
        let result = await service.apply(try await service.preview(try await f.items(), rules: f.rules))
        #expect(result.failure?.contains("rolled back") == true && result.journal == nil && result.operations.count == 2)
        #expect(try f.inventory() == before)
    }

    @Test func blockedRollbackRetainsActualChangedPathsAndNeverClobbersExternalOriginal() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        let probe = RenameProbe { count, _, _ in
            if count == 4 { try f.file("a", "external"); throw BatchRenameFailure("Injected failure") }
        }
        let service = BatchRenameService(authorize: probe.authorize)
        let result = await service.apply(try await service.preview(try await f.items(), rules: f.rules))
        let journal = try #require(result.journal)
        #expect(journal.entries.count == 1 && journal.entries[0].renamed == "new-a" && result.failure?.contains("remain changed") == true)
        #expect(try Data(contentsOf: f.url("a")) == Data("external".utf8))
        #expect(try Data(contentsOf: f.url("new-a")) == Data("original".utf8))
        #expect(await service.undo(journal).operations.isEmpty)
        try FileManager.default.removeItem(at: f.url("a"))
        let retried = await service.undo(journal)
        #expect(retried.failure == nil && retried.journal == nil && f.exists("a"))
    }

    @Test func cancellationBeforeAndDuringApplyWaitsForUncancelledRecovery() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        let before = try f.inventory()
        let probe = RenameProbe { count, _, _ in
            if count == 4 { withUnsafeCurrentTask { $0?.cancel() } }
            if count == 5 { #expect(!Task.isCancelled) }
        }
        let service = BatchRenameService(authorize: probe.authorize), preview = try await service.preview(try await f.items(), rules: f.rules)
        let early = Task { withUnsafeCurrentTask { $0?.cancel() }; return await service.apply(preview) }
        #expect(await early.value.operations.isEmpty)
        let partial = Task { await service.apply(preview) }; let result = await partial.value
        #expect(result.failure?.contains("Cancelled") == true && result.journal == nil && result.operations.count == 2)
        #expect(try f.inventory() == before)
    }

    @Test func undoPreflightsAllEntriesAndRefusesChangedFilesAndOccupiedOldNames() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        let service = BatchRenameService(), applied = await service.apply(try await service.preview(try await f.items(), rules: f.rules))
        let journal = try #require(applied.journal)
        try f.file("a", "external")
        let blocked = await service.undo(journal)
        #expect(blocked.failure != nil && blocked.operations.isEmpty && blocked.journal?.entries.count == 2)
        try FileManager.default.removeItem(at: f.url("a")); try Data("edited".utf8).write(to: f.url("new-a"))
        let changed = await service.undo(journal)
        #expect(changed.failure != nil && changed.operations.isEmpty && f.exists("new-b") && !f.exists("b"))
    }

    @Test func failedUndoRollsBackUndoAndKeepsRefreshedJournalForRetry() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a"); try f.file("b")
        // Apply: four checks; Undo: two preflights + two commits. Fail second Undo commit once.
        let probe = RenameProbe { count, _, _ in if count == 8 { throw BatchRenameFailure("Undo denied") } }
        let service = BatchRenameService(authorize: probe.authorize)
        let applied = await service.apply(try await service.preview(try await f.items(), rules: f.rules))
        let first = await service.undo(try #require(applied.journal))
        #expect(first.failure?.contains("rolled back") == true && first.journal?.entries.count == 2 && f.exists("new-a") && f.exists("new-b"))
        let retry = await service.undo(try #require(first.journal))
        #expect(retry.failure == nil && retry.journal == nil && f.exists("a") && f.exists("b"))
    }
}

@MainActor
struct BatchRenameViewModelTests {
    @Test func cancelledPreviewRetainsBusyLifetimeAndRejectsLateProviderCompletion() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let preview = try await BatchRenameService().preview(try await f.items(), rules: f.rules)
        let service = HeldRenamePreview(preview), model = BatchRenameViewModel(items: try await f.items(), service: service, session: FileOperationSession())
        model.rules = f.rules; model.makePreview()
        for _ in 0..<500 { if await service.started { break }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(await service.started); model.cancel(); #expect(model.isBusy)
        model.rules.prefix = "different-"; await service.release(); await settled(model)
        #expect(!model.isBusy && model.preview == nil && !model.canApply && f.exists("a"))
    }
    @Test func explicitPreviewInvalidationApplyUndoLeaseAndActualStateRefresh() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let session = FileOperationSession(); var refreshes = 0
        let model = BatchRenameViewModel(items: try await f.items(), service: BatchRenameService(), session: session, didFinish: { operations in
            #expect(session.isBusy && !operations.isEmpty); refreshes += 1
        })
        #expect(model.preview == nil && !model.canApply && f.exists("a"))
        model.apply(); #expect(!session.isBusy && f.exists("a"))
        model.rules.prefix = "new-"; model.makePreview(); await settled(model)
        #expect(model.canApply && f.exists("a") && !f.exists("new-a"))
        model.rules.suffix = "-x"; #expect(!model.canApply && model.preview == nil)
        model.rules.suffix = ""; model.makePreview(); await settled(model)
        model.apply(); #expect(session.isBusy && model.isBusy); await settled(model)
        #expect(!session.isBusy && model.canUndo && !model.canEdit && f.exists("new-a") && refreshes == 1)
        model.undo(); await settled(model)
        #expect(!session.isBusy && !model.canUndo && f.exists("a") && refreshes == 2 && model.preview == nil)
    }

    @Test func sharedLeaseAndUnmountPreventUnreviewedWrites() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let session = FileOperationSession(), model = BatchRenameViewModel(items: try await f.items(), service: BatchRenameService(), session: session)
        model.rules = f.rules; model.makePreview(); await settled(model)
        #expect(session.begin()); model.apply(); #expect(!model.isBusy && f.exists("a")); session.end()
        model.storageDidUnmount(f.root); #expect(model.preview == nil && !model.canApply)
    }

    @Test func evidenceAndStoragePolicyBlockApplyAndUndoAtActualServiceBoundary() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let protection = EvidenceProtection(), evidence = EvidenceAccessGuard(protection: protection)
        let policy = StoragePolicyService(service: FileOperationsService(), policy: .localOnly, classify: { _ in .otherCloud })
        let service = BatchRenameService { operation, destination in
            try await policy.checkWrite(destination); try await evidence.authorize(operation, destination: destination)
        }
        let preview = try await service.preview(try await f.items(), rules: f.rules)
        #expect(await service.apply(preview).operations.isEmpty && f.exists("a"))
        await policy.setPolicy(.unrestricted)
        protection.replace([try await evidence.makeSource(f.root)])
        #expect(await service.apply(preview).operations.isEmpty && f.exists("a"))
        protection.replace([])
        let applied = await service.apply(preview), journal = try #require(applied.journal)
        protection.replace([try await evidence.makeSource(f.root)])
        #expect(await service.undo(journal).operations.isEmpty && f.exists("new-a"))
        protection.replace([]); await policy.setPolicy(.localOnly)
        #expect(await service.undo(journal).operations.isEmpty && f.exists("new-a"))
    }

    @Test func owningSheetBlocksWorkspaceWindowAndOtherToolAdmission() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let model = WorkspaceViewModel(store: WorkspaceStore(url: f.root.appendingPathComponent("state.json")))
        await model.start(); await model.panes.activePane.browser.navigate(to: f.root)
        model.panes.activePane.browser.selection = [f.url("a")]
        #expect(model.canBatchRename); model.openBatchRename()
        #expect(model.batchRename != nil && model.hasPendingFileDialog && !model.canClose && !model.canManage)
        model.openComparison(); model.openDuplicateFinder()
        #expect(model.comparison == nil && model.duplicateFinder == nil && model.library.makeWindow() == nil)
        model.closeBatchRename(); #expect(model.canClose && !model.hasPendingFileDialog)
        #expect(await model.flush())
    }
    @Test func capturedSelectionRefreshesBothWindowsThroughExistingContainerCallbacks() async throws {
        let f = try RenameFixture(); defer { f.remove() }; try f.file("a")
        let first = WorkspaceViewModel(store: WorkspaceStore(url: f.root.appendingPathComponent("state.json")))
        await first.start()
        let saved = try #require(first.library.makeWindow())
        let second = WorkspaceViewModel(library: first.library, window: saved); await second.start()
        let origin = first.panes.activePane.browser, other = second.panes.activePane.browser
        await origin.navigate(to: f.root); await other.navigate(to: f.root)
        origin.selection = [f.url("a")]; first.openBatchRename()
        let batch = try #require(first.batchRename); batch.rules = f.rules
        batch.makePreview(); await settled(batch); batch.apply(); await settled(batch)
        #expect(origin.items.contains { $0.name == "new-a" } && other.items.contains { $0.name == "new-a" })
        #expect(!origin.items.contains { $0.name == "a" } && !other.items.contains { $0.name == "a" })
        batch.undo(); await settled(batch)
        #expect(origin.items.contains { $0.name == "a" } && other.items.contains { $0.name == "a" })
        first.closeBatchRename(); #expect(await first.flush())
    }
    private func settled(_ model: BatchRenameViewModel) async {
        for _ in 0..<500 { if !model.isBusy { return }; try? await Task.sleep(for: .milliseconds(10)) }
        Issue.record("Batch Rename did not settle")
    }
}

private actor RenameProbe {
    var calls = 0
    let hook: @Sendable (Int, FileOperation, URL) async throws -> Void
    init(_ hook: @escaping @Sendable (Int, FileOperation, URL) async throws -> Void) { self.hook = hook }
    func authorize(_ operation: FileOperation, _ destination: URL) async throws { calls += 1; try await hook(calls, operation, destination) }
}
private actor HeldRenamePreview: BatchRenaming {
    let value: BatchRenamePreview
    var started = false
    private var continuation: CheckedContinuation<BatchRenamePreview, Never>?
    init(_ value: BatchRenamePreview) { self.value = value }
    func preview(_ items: [FileItem], rules: BatchRenameRules) async throws -> BatchRenamePreview {
        started = true; return await withCheckedContinuation { continuation = $0 }
    }
    func release() { continuation?.resume(returning: value); continuation = nil }
    func apply(_ preview: BatchRenamePreview) async -> BatchRenameOutcome { BatchRenameOutcome(journal: nil, failure: "Unexpected Apply", operations: []) }
    func undo(_ journal: BatchRenameJournal) async -> BatchRenameOutcome { BatchRenameOutcome(journal: journal, failure: "Unexpected Undo", operations: []) }
}
private struct RenameFixture: Sendable {
    let root: URL
    var rules: BatchRenameRules { var value = BatchRenameRules(); value.prefix = "new-"; return value }
    init() throws { root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderRename-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    func url(_ name: String) -> URL { root.appendingPathComponent(name) }
    @discardableResult func file(_ name: String, _ text: String = "original") throws -> URL {
        let url = url(name); try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000), .posixPermissions: 0o600], ofItemAtPath: url.path); return url
    }
    func directory(_ name: String) throws { try FileManager.default.createDirectory(at: url(name), withIntermediateDirectories: true) }
    func items() async throws -> [FileItem] { try await FileSystemService().contents(of: root) }
    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }
    /// Exclude ctime: the filesystem necessarily changes it when names change. Check all bytes/mtime/inode/mode.
    func inventory(removingPrefix prefix: String = "") throws -> [String: String] {
        var result: [String: String] = [:]
        let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        for url in urls {
            let name = url.lastPathComponent, key = name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if attributes[.type] as? FileAttributeType == .typeDirectory {
                result[key] = "directory"
                for child in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) { result[key+"/"+child.lastPathComponent] = try Data(contentsOf: child).base64EncodedString() }
            } else {
                result[key] = try Data(contentsOf: url).base64EncodedString() + "|\(attributes[.modificationDate] ?? "")|\(attributes[.systemFileNumber] ?? "")|\(attributes[.posixPermissions] ?? "")"
            }
        }
        return result
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
