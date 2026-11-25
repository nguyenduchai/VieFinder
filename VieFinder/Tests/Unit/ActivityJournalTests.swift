import AppKit
import Testing
@testable import VieFinder

@MainActor
struct ActivityJournalTests {
    @Test func renameIsRecordedAndUndoRestoresTheOriginalNameThenRedoReappliesIt() async throws {
        let f = try ActivityFixture(); defer { f.remove() }
        let file = try f.write("Original.txt")
        await f.browser.navigate(to: f.folder)
        await f.model.run([.rename(file, name: "Renamed.txt")])
        let entry = try #require(f.journal.entries.first)
        #expect(entry.kind == .rename && entry.items.count == 1 && entry.outcome == .completed)
        #expect(f.journal.undoTarget(for: f.workspace)?.id == entry.id)

        let plan = ActivityUndoPlanner.plan(entry, isProtected: { _ in false })
        #expect(plan.runnable.count == 1 && plan.steps.first?.action == .restoreName)
        let outcome = try #require(await f.model.performUndo(plan))
        #expect(outcome.items.count == 1 && outcome.blocked.isEmpty)
        let undo = f.journal.recordReversal(of: entry, items: outcome.items, blocked: outcome.blocked, failure: outcome.failure)
        #expect(f.exists("Original.txt") && !f.exists("Renamed.txt"))
        #expect(f.journal.entry(entry.id)?.undoneBy == undo.id)
        #expect(f.journal.undoTarget(for: f.workspace) == nil)
        #expect(f.journal.redoTarget(for: f.workspace)?.id == undo.id)

        let redoPlan = ActivityUndoPlanner.plan(undo, isProtected: { _ in false })
        let redo = try #require(await f.model.performUndo(redoPlan))
        let redoEntry = f.journal.recordReversal(of: undo, items: redo.items, blocked: redo.blocked, failure: nil)
        #expect(redoEntry.role == .redo && f.exists("Renamed.txt") && !f.exists("Original.txt"))
        #expect(f.journal.undoTarget(for: f.workspace)?.id == redoEntry.id)
        #expect(f.journal.redoTarget(for: f.workspace) == nil)
    }

    @Test func undoLeavesAChangedFileAlone() async throws {
        let f = try ActivityFixture(); defer { f.remove() }
        let file = try f.write("Report.txt")
        await f.browser.navigate(to: f.folder)
        await f.model.run([.rename(file, name: "Report v2.txt")])
        let entry = try #require(f.journal.entries.first)
        try Data("edited by another app, longer".utf8).write(to: f.folder.appendingPathComponent("Report v2.txt"))
        let plan = ActivityUndoPlanner.plan(entry, isProtected: { _ in false })
        #expect(plan.runnable.isEmpty)
        #expect(plan.blockedSteps.first?.blocked?.contains("Changed") == true)
        let outcome = try #require(await f.model.performUndo(plan))
        #expect(outcome.items.isEmpty && outcome.blocked.count == 1)
        #expect(f.exists("Report v2.txt") && !f.exists("Report.txt"))
    }

    @Test func undoNeverOverwritesAnItemThatTookTheOriginalName() async throws {
        let f = try ActivityFixture(); defer { f.remove() }
        let file = try f.write("A.txt")
        await f.browser.navigate(to: f.folder)
        await f.model.run([.rename(file, name: "B.txt")])
        let entry = try #require(f.journal.entries.first)
        _ = try f.write("A.txt", contents: "newcomer")
        let plan = ActivityUndoPlanner.plan(entry, isProtected: { _ in false })
        #expect(plan.runnable.isEmpty && plan.blockedSteps.first?.blocked?.contains("already taken") == true)
        _ = await f.model.performUndo(plan)
        #expect(try String(contentsOf: f.folder.appendingPathComponent("A.txt"), encoding: .utf8) == "newcomer")
        #expect(f.exists("B.txt"))
    }

    @Test func trashCanBePutBackAndCopiesGoToTheTrash() async throws {
        let f = try ActivityFixture(); defer { f.remove() }
        let doomed = try f.write("Draft.docx")
        let source = try f.write("Source.pdf")
        let other = f.folder.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        await f.browser.navigate(to: f.folder)

        await f.model.run([.trash(doomed)])
        let trashed = try #require(f.journal.entries.first)
        #expect(trashed.kind == .trash && trashed.items.first?.change == .trashed && !f.exists("Draft.docx"))
        let putBack = try #require(await f.model.performUndo(ActivityUndoPlanner.plan(trashed, isProtected: { _ in false })))
        #expect(putBack.blocked.isEmpty && f.exists("Draft.docx"))
        f.journal.recordReversal(of: trashed, items: putBack.items, blocked: [], failure: nil)

        await f.model.run([.copy(source, to: other)])
        let copied = try #require(f.journal.entries.first)
        #expect(copied.kind == .copy && FileManager.default.fileExists(atPath: other.appendingPathComponent("Source.pdf").path))
        let removed = try #require(await f.model.performUndo(ActivityUndoPlanner.plan(copied, isProtected: { _ in false })))
        #expect(removed.items.first?.change == .trashed)
        #expect(!FileManager.default.fileExists(atPath: other.appendingPathComponent("Source.pdf").path) && f.exists("Source.pdf"))
    }

    @Test func protectedLocationsAndUnsafeEntriesAreNeverUndone() throws {
        let journal = ActivityJournal(url: nil)
        let workspace = UUID(), url = URL(fileURLWithPath: "/synthetic/Evidence/a.txt")
        let item = ActivityItem(change: .relocated, original: url.deletingLastPathComponent().appendingPathComponent("b.txt"), result: url,
                                stamp: ActivityStamp(device: 1, inode: 2, size: 3, modifiedSeconds: 4, modifiedNanoseconds: 5, isDirectory: false))
        let evidence = journal.record(ActivityEntry(workspaceID: workspace, kind: .evidenceCopy, items: [item], requested: 1, completed: 1, verified: 1))
        #expect(journal.undoBlock(evidence) == .evidence)
        var replaced = item; replaced.replacedExisting = true
        let replacing = journal.record(ActivityEntry(workspaceID: workspace, kind: .move, items: [replaced], requested: 1, completed: 1))
        #expect(journal.undoBlock(replacing) == .replaced)
        let plain = journal.record(ActivityEntry(workspaceID: workspace, kind: .rename, items: [item], requested: 1, completed: 1))
        let plan = ActivityUndoPlanner.plan(plain, isProtected: { EvidenceProtection.contains(URL(fileURLWithPath: "/synthetic/Evidence"), $0) })
        #expect(plan.runnable.isEmpty && plan.steps.first?.blocked?.contains("Evidence") == true)
    }

    @Test func undoExpiresAfterSevenDaysAndBeyondTheFiftyMostRecentOperations() {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let journal = ActivityJournal(url: nil, now: { clock })
        let workspace = UUID()
        let item = ActivityItem(change: .created, result: URL(fileURLWithPath: "/synthetic/x"), stamp: nil)
        let old = journal.record(ActivityEntry(date: clock, workspaceID: workspace, kind: .newFolder, items: [item], requested: 1, completed: 1))
        #expect(journal.canUndo(old))
        for _ in 0..<ActivityJournal.undoDepth {
            journal.record(ActivityEntry(date: clock, workspaceID: workspace, kind: .copy, items: [item], requested: 1, completed: 1))
        }
        #expect(journal.undoBlock(old) == .tooOld)
        clock.addTimeInterval(ActivityJournal.undoWindow + 60)
        #expect(journal.undoBlock(journal.entries[0]) == .expired)
        #expect(journal.undoTarget(for: workspace) == nil)
    }

    @Test func entriesPersistAndRetentionRemovesOldOnes() async throws {
        let f = try BrowserFixture(); defer { f.remove() }
        let url = f.root.appendingPathComponent("activity.json")
        let now = Date()
        let journal = ActivityJournal(url: url, retentionDays: 30, now: { now })
        let workspace = UUID()
        journal.record(ActivityEntry(date: now.addingTimeInterval(-40 * 86_400), workspaceID: workspace, kind: .move, requested: 1, completed: 0, failure: "x"))
        journal.record(ActivityEntry(date: now, workspaceID: workspace, kind: .rename, requested: 2, completed: 2, notes: ["“quoted”"]))
        await journal.flush()
        let reloaded = ActivityJournal(url: url, retentionDays: 30, now: { now })
        await reloaded.load()
        #expect(reloaded.entries.count == 1 && reloaded.entries.first?.kind == .rename && reloaded.entries.first?.notes == ["“quoted”"])
        #expect(reloaded.loadFailure == nil)
    }

    @Test func csvQuotesFieldsAndNeutralizesFormulas() {
        #expect(ActivityCSV.field("a,\"b\"") == "\"a,\"\"b\"\"\"")
        #expect(ActivityCSV.field("=SUM(A1)") == "\"'=SUM(A1)\"")
        let entry = ActivityEntry(workspaceID: UUID(), kind: .trash,
                                  items: [ActivityItem(change: .trashed, original: URL(fileURLWithPath: "/a/b.txt"), result: URL(fileURLWithPath: "/T/b.txt"))],
                                  requested: 1, completed: 1)
        let csv = ActivityCSV.csv([entry], workspaceName: { _ in "HS" })
        #expect(csv.hasPrefix("date,workspace,operation"))
        #expect(csv.contains("\"trash\"") && csv.contains("\"/a/b.txt\",\"Trash\""))
    }
}

@MainActor
private final class ActivityFixture {
    let root: URL, folder: URL, trash: URL
    let journal = ActivityJournal(url: nil)
    let workspace = UUID()
    let browser: FileBrowserViewModel
    let model: FileOperationsViewModel
    private let pasteboard = NSPasteboard.withUniqueName()

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VieFinderActivity-\(UUID().uuidString)", isDirectory: true)
        folder = root.appendingPathComponent("Case", isDirectory: true)
        trash = root.appendingPathComponent("Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let trashFolder = trash
        let service = FileOperationsService(trash: { url in
            let destination = trashFolder.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        })
        browser = FileBrowserViewModel(files: FileSystemService(), access: ActivityAccess(), opener: ActivityOpener())
        model = FileOperationsViewModel(browser: browser, service: service, access: ActivityAccess(), clipboard: FileClipboardService(pasteboard: pasteboard))
        model.activity = journal
        model.activityWorkspaceID = workspace
    }

    @discardableResult
    func write(_ name: String, contents: String = "abc") throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }
    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }
    func remove() { pasteboard.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
}

@MainActor private final class ActivityAccess: WorkspaceAccessProviding {
    var homeDirectory: URL? { nil }
    var bookmarks: [FolderBookmark] = []
    var persistenceIssue: String? { nil }
    var didChange: (@MainActor () -> Void)?
    func hasGrant(for url: URL) -> Bool { true }
    func chooseFolder(startingAt url: URL?) async -> URL? { nil }
    func restoreBookmarks(_ values: [FolderBookmark]) async { bookmarks = values }
    func restoredURL(for url: URL) -> URL { url }
}

@MainActor private final class ActivityOpener: FileOpening { func open(_ url: URL) throws {} }
