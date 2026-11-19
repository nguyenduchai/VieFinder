import CoreGraphics
import CoreText
import Darwin
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import CaseFinder

@Suite(.serialized)
struct OCRTests {
    @Test func realVisionReadsImageOnlyPDFAndKeepsBlankPageMappingWithoutSourceWrites() async throws {
        let f = try OCRFixture(); defer { f.remove() }
        let url = try f.pdf("scan.pdf", pages: [["ALPHA RECORD"], [], ["BETA ACCOUNT 3491"]])
        let bytes = try Data(contentsOf: url), before = try f.attributes(url)
        #expect(PDFDocument(url: url)?.page(at: 0)?.string?.isEmpty != false)
        let doc = try await OCRService().recognize(url, workspaceID: f.workspace, language: "en-US", progress: { _ in })
        #expect(doc.pages.count == 3 && doc.pages.map(\.number) == [1, 2, 3])
        #expect(doc.pages[0].text.localizedCaseInsensitiveContains("ALPHA"))
        #expect(doc.pages[1].text.isEmpty && doc.pages[1].meanLineConfidence == nil)
        #expect(doc.pages[2].text.localizedCaseInsensitiveContains("BETA"))
        #expect(try Data(contentsOf: url) == bytes && f.attributes(url) == before)
        let store = OCRIndexStore(root: f.url("index")); try await store.save(doc, in: f.workspace)
        let result = try await store.search("BETA", in: f.workspace)
        #expect(result.hits.count == 1 && result.hits[0].page == 3 && result.hits[0].snippet.contains("BETA"))
    }
    @Test func realVisionReadsImagesAndUsesOnlyRuntimeReportedLanguages() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let service = OCRService()
        let languages = try await service.supportedLanguages(); #expect(languages.contains("en-US"))
        let image = try f.png("image.png", lines: ["PHASE FIFTEEN", "Nguyễn Văn An"])
        let language = languages.first { $0.hasPrefix("vi-") } ?? "en-US"
        let result = try await service.recognize(image, workspaceID: f.workspace, language: language, progress: { _ in })
        #expect(result.kind == .image && result.pages.count == 1 && !result.pages[0].text.isEmpty)
        #expect(result.languages == [language] && result.pages[0].meanLineConfidence != nil)
        await #expect(throws: OCRFailure.self) { try await service.recognize(image, workspaceID: f.workspace, language: "not-supported", progress: { _ in }) }
    }
    @Test func sourceReaderRefusesLinksSpecialFilesParentReplacementAndHugeInputs() throws {
        let f = try OCRFixture(); defer { f.remove() }; let url = try f.file("A/source.pdf", "abc")
        let reader = try OCRSourceReader(url)
        try FileManager.default.createSymbolicLink(at: f.url("link.pdf"), withDestinationURL: url)
        #expect(throws: (any Error).self) { try OCRSourceReader(f.url("link.pdf")) }
        #expect(mkfifo(f.url("pipe.pdf").path, 0o600) == 0)
        #expect(throws: (any Error).self) { try OCRSourceReader(f.url("pipe.pdf")) }
        try FileManager.default.moveItem(at: f.url("A"), to: f.url("Moved"))
        try FileManager.default.createSymbolicLink(at: f.url("A"), withDestinationURL: f.url("Moved"))
        #expect(throws: OCRFailure.self) { try reader.verify() }
        let large = try f.file("huge.pdf", "")
        let handle = try FileHandle(forWritingTo: large); try handle.truncate(atOffset: UInt64(OCRLimits.inputBytes + 1)); try handle.close()
        #expect(throws: OCRFailure.self) { try OCRSourceReader(large) }
    }
    @Test func unsupportedDamagedLockedAndKnownNonlocalInputsFailVisibly() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let service = OCRService()
        for url in [try f.file("bad.pdf", "not a PDF"), try f.file("text.txt", "not an image"), try f.pdf("locked.pdf", pages: [["LOCKED"]], locked: true)] {
            await #expect(throws: (any Error).self) { try await service.recognize(url, workspaceID: f.workspace, language: "en-US", progress: { _ in }) }
        }
        let local = try f.file("local.pdf", "x")
        #expect(throws: OCRFailure.self) { try OCRSourceReader(local, availability: { _ in .cloudOnly }) }
        let tiny = try f.tinyPDF()
        await #expect(throws: (any Error).self) { try await service.recognize(tiny, workspaceID: f.workspace, language: "en-US", progress: { _ in }) }
    }
    @Test func cancellationAndObservedEditsCannotReturnPartialDocument() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let service = OCRService()
        let url = try f.pdf("cancel.pdf", pages: [["FIRST PAGE"], ["SECOND PAGE"]])
        let task = Task { try await service.recognize(url, workspaceID: f.workspace, language: "en-US") { _ in withUnsafeCurrentTask { $0?.cancel() } } }
        await #expect(throws: CancellationError.self) { try await task.value }
        await #expect(throws: (any Error).self) {
            try await service.recognize(url, workspaceID: f.workspace, language: "en-US") { progress in
                if progress.completedPages == 1 { try? Data("changed".utf8).write(to: url) }
            }
        }
    }
    @Test func indexesRoundTripPrivatelyPerWorkspaceAndNeverPersistQueueWork() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(text: "Account 123")
        let store = OCRIndexStore(root: f.url("index")); try await store.save(doc, in: f.workspace)
        let reopened = OCRIndexStore(root: f.url("index"))
        #expect(try await reopened.documents(in: f.workspace).count == 1)
        #expect(try await reopened.documents(in: UUID()).isEmpty)
        let path = f.url("index/\(f.workspace.uuidString)/\(doc.source.key).json")
        let attrs = try FileManager.default.attributesOfItem(atPath: path.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let folder = try FileManager.default.attributesOfItem(atPath: path.deletingLastPathComponent().path)
        #expect((folder[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        #expect(json["pages"] != nil && json["workspaceID"] != nil && json["queue"] == nil && json["status"] == nil)
    }
    @Test func snippetsMatchLiteralUnicodeTextAndRevalidateSourceBeforeTextOrHits() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(text: "Thông tin Nguyễn Văn An [1] Account 74391")
        let store = OCRIndexStore(root: f.url("index")); try await store.save(doc, in: f.workspace)
        let result = try await store.search("NGUYEN", in: f.workspace), hit = try #require(result.hits.first)
        #expect(result.totalMatches == 1 && hit.page == 1 && hit.snippet.contains("Nguyễn"))
        #expect(try await store.pageText(hit, in: f.workspace) == doc.pages[0].text)
        #expect(try await store.search("[1]", in: f.workspace).totalMatches == 1)
        try Data("changed source".utf8).write(to: doc.source.url)
        let stale = try await store.search("Account", in: f.workspace)
        #expect(stale.hits.isEmpty && stale.skippedDocuments == 1)
        await #expect(throws: (any Error).self) { try await store.pageText(hit, in: f.workspace) }
    }
    @Test func invalidRecordsCannotReplaceACompleteIndexAndChangedSourceSaveIsRejected() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(text: "original index")
        let store = OCRIndexStore(root: f.url("index")); try await store.save(doc, in: f.workspace)
        let path = f.url("index/\(f.workspace.uuidString)/\(doc.source.key).json"), before = try Data(contentsOf: path)
        var bad = doc; bad.version = 99
        await #expect(throws: OCRFailure.self) { try await store.save(bad, in: f.workspace) }
        await #expect(throws: OCRFailure.self) { try await store.save(doc, in: UUID()) }
        try Data("changed".utf8).write(to: doc.source.url)
        await #expect(throws: (any Error).self) { try await store.save(doc, in: f.workspace) }
        #expect(try Data(contentsOf: path) == before)
        let invalid = OCRDocument(workspaceID: f.workspace, source: doc.source, kind: .pdf, recognizedAt: Date(), visionRevision: 3, languages: ["en-US"], pages: [OCRPage(number: 2, text: "wrong page", meanLineConfidence: nil)])
        #expect(throws: OCRFailure.self) { try invalid.validate(for: f.workspace) }
    }
    @Test func corruptSymlinkAndOversizedIndexesFailClosedAndClearKeepsSources() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(text: "indexed")
        let store = OCRIndexStore(root: f.url("index")); try await store.save(doc, in: f.workspace)
        let path = f.url("index/\(f.workspace.uuidString)/\(doc.source.key).json"), original = try Data(contentsOf: doc.source.url)
        try Data("bad JSON".utf8).write(to: path)
        await #expect(throws: (any Error).self) { try await store.search("indexed", in: f.workspace) }
        try FileManager.default.removeItem(at: path); try FileManager.default.createSymbolicLink(at: path, withDestinationURL: doc.source.url)
        await #expect(throws: (any Error).self) { try await store.documents(in: f.workspace) }
        try FileManager.default.removeItem(at: path); try Data().write(to: path)
        let handle = try FileHandle(forWritingTo: path); try handle.truncate(atOffset: UInt64(OCRLimits.indexFileBytes + 1)); try handle.close()
        await #expect(throws: (any Error).self) { try await store.documents(in: f.workspace) }
        try await store.clear(f.workspace)
        #expect(try await store.documents(in: f.workspace).isEmpty && Data(contentsOf: doc.source.url) == original)
    }
    @Test func malformedQueriesDirectoryRedirectAndDocumentCountLimitsAreRefused() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let store = OCRIndexStore(root: f.url("index"))
        for query in ["", "\0", String(repeating: "a", count: 513)] { await #expect(throws: OCRFailure.self) { try await store.search(query, in: f.workspace) } }
        let doc = try f.document(text: "text")
        try FileManager.default.createDirectory(at: f.url("index"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: f.url("index/\(f.workspace.uuidString)"), withDestinationURL: f.root)
        await #expect(throws: (any Error).self) { try await store.save(doc, in: f.workspace) }
        await #expect(throws: (any Error).self) { try await store.clear(f.workspace) }
        #expect(FileManager.default.fileExists(atPath: doc.source.url.path))
        try FileManager.default.removeItem(at: f.url("index/\(f.workspace.uuidString)"))
        try FileManager.default.createDirectory(at: f.url("index/\(f.workspace.uuidString)"), withIntermediateDirectories: true)
        for number in 0...OCRLimits.documents { try Data().write(to: f.url("index/\(f.workspace.uuidString)/\(String(format: "%064x", number)).json")) }
        await #expect(throws: (any Error).self) { try await store.documents(in: f.workspace) }
    }
}

@MainActor
@Suite(.serialized)
struct OCRViewModelTests {
    @Test func queueIsExplicitSerialAndSurvivesIndependentJobFailuresWithRetry() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let a = try f.document(name: "a.pdf"), b = try f.document(name: "b.pdf")
        let service = OCRProbe(documents: [a, b], failOnce: [a.source.url]), store = OCRMemoryIndex()
        let model = OCRViewModel(workspaceID: f.workspace, inputs: [a.source.url, b.source.url], service: service, index: store)
        await model.load(); #expect(model.jobs.isEmpty); #expect(await service.calls == 0)
        model.enqueue(); #expect(model.jobs.allSatisfy { $0.state == .queued }); #expect(await service.calls == 0)
        model.start(); await settled(model)
        #expect(model.jobs.map(\.state) == [.failed, .completed]); #expect(await service.maximumActive == 1)
        let id = try #require(model.jobs.first?.id); model.retry(id); #expect(model.jobs[0].state == .queued)
        model.start(); await settled(model); #expect(model.jobs.allSatisfy { $0.state == .completed })
        #expect(await store.saved.count == 2)
    }
    @Test func cancelWaitsForIgnoredProviderAndRejectsItsLateDocument() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(), store = OCRMemoryIndex()
        let service = OCRProbe(documents: [doc], held: true)
        let model = OCRViewModel(workspaceID: f.workspace, inputs: [doc.source.url], service: service, index: store)
        model.enqueue(); model.start(); await started(service)
        model.cancelAll(); #expect(model.isBusy && model.jobs[0].state == .cancelling)
        await service.release(); await settled(model)
        #expect(model.jobs[0].state == .cancelled); #expect(await store.saved.isEmpty)
    }
    @Test func cancellingAQueuedJobLeavesOtherJobsAndNoWorkReplaysOnNewPresentation() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let a = try f.document(name: "a.pdf"), b = try f.document(name: "b.pdf"), store = OCRMemoryIndex()
        let service = OCRProbe(documents: [a, b])
        let model = OCRViewModel(workspaceID: f.workspace, inputs: [a.source.url, b.source.url], service: service, index: store)
        model.enqueue(); model.cancel(model.jobs[0].id); model.start(); await settled(model)
        #expect(model.jobs.map(\.state) == [.cancelled, .completed])
        let reopened = OCRViewModel(workspaceID: f.workspace, inputs: [], service: service, index: store)
        await reopened.load(); #expect(reopened.jobs.isEmpty && reopened.result == nil && reopened.documents.count == 1)
    }
    @Test func lateCancellationAfterIndexCommitKeepsIndexedStateAndContinuesQueue() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let a = try f.document(name: "a.pdf"), b = try f.document(name: "b.pdf")
        let service = OCRProbe(documents: [a, b]), store = OCRMemoryIndex(cancelAfterFirstCommit: true)
        let model = OCRViewModel(workspaceID: f.workspace, inputs: [a.source.url, b.source.url], service: service, index: store)
        model.enqueue(); model.start(); await settled(model)
        #expect(model.jobs.map(\.state) == [.completed, .completed]); #expect(await store.saved.count == 2)
    }
    @Test func changedQueryAndVolumeLossRejectLateIndexSearchAndCancelOnlyAffectedJobs() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(), service = OCRProbe(documents: [doc])
        let store = OCRHeldIndex(hit: OCRSearchHit(source: doc.source, page: 1, snippet: "old query", recognizedAt: doc.recognizedAt))
        let model = OCRViewModel(workspaceID: f.workspace, inputs: [doc.source.url], service: service, index: store)
        model.query = "old"; model.search()
        for _ in 0..<500 { if await store.started { break }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(await store.started); model.query = "new"; #expect(model.isBusy)
        await store.release(); await settled(model); #expect(model.result == nil && model.query == "new")
        model.enqueue(); model.storageDidUnmount(f.root)
        #expect(model.jobs[0].state == .cancelled && model.result == nil && model.failure?.contains("disconnected") == true)
    }
    @Test func wrongWorkspaceOrSourceFromProviderCannotBeIndexedAndSelectionIsRevalidated() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(), other = try f.document(name: "other.pdf"), store = OCRMemoryIndex()
        let service = OCRProbe(documents: [doc], replacement: other)
        let model = OCRViewModel(workspaceID: f.workspace, inputs: [doc.source.url], service: service, index: store)
        model.enqueue(); model.start(); await settled(model)
        #expect(model.jobs[0].state == .failed); #expect(await store.saved.isEmpty)
        let actual = OCRIndexStore(root: f.url("index")); try await actual.save(doc, in: f.workspace)
        let review = OCRViewModel(workspaceID: f.workspace, inputs: [], service: OCRService(), index: actual)
        review.query = "Account"; review.search(); await settled(review); review.selection = review.result?.hits.first?.id
        try Data("changed".utf8).write(to: doc.source.url); review.readPage(); await settled(review)
        #expect(review.pageText == nil && review.failure != nil)
    }
    @Test func workspaceToolAdmissionAndDeletionProtectIndexesAndDocuments() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let store = OCRMemoryIndex()
        let library = WorkspaceLibrary(store: WorkspaceStore(url: f.url("workspaces.json")), ocrIndex: store)
        let model = WorkspaceViewModel(library: library, window: library.windows[0]); await model.start()
        model.openOCR(); #expect(model.ocr != nil && model.hasPendingFileDialog && !model.canClose && !model.canManage)
        model.openSearch(); model.openComparison(); model.openDuplicateFinder()
        #expect(model.fileSearch == nil && model.comparison == nil && model.duplicateFinder == nil && library.makeWindow() == nil)
        model.closeOCR(); #expect(model.ocr == nil)
        let id = model.activeWorkspaceID; await store.setClearFailure(true)
        await model.delete(id); #expect(model.activeWorkspaceID == id && model.ocrDeletionFailure != nil && library.workspaces.contains { $0.id == id })
        await store.setClearFailure(false); await model.delete(id)
        #expect(!library.workspaces.contains { $0.id == id }); #expect(await store.cleared.contains(id))
    }
    @Test func queueLimitsClearAndUnavailableSourceNeverRunUnexpectedWork() async throws {
        let f = try OCRFixture(); defer { f.remove() }; let doc = try f.document(), service = OCRProbe(documents: [doc]), store = OCRMemoryIndex()
        let model = OCRViewModel(workspaceID: f.workspace, inputs: Array(repeating: doc.source.url, count: 101), service: service, index: store)
        model.enqueue(); #expect(!model.canQueue && model.jobs.isEmpty)
        let offline = OCRViewModel(workspaceID: f.workspace, inputs: [doc.source.url], service: service, index: store, unavailable: { _ in f.root })
        offline.enqueue(); offline.start(); await settled(offline)
        #expect(offline.jobs[0].state == .failed); #expect(await service.calls == 0)
        offline.clearIndex(); await settled(offline); #expect(offline.documents.isEmpty && offline.result == nil)
        #expect(FileManager.default.fileExists(atPath: doc.source.url.path))
    }
    private func settled(_ model: OCRViewModel) async {
        for _ in 0..<1_000 { if !model.isBusy { return }; try? await Task.sleep(for: .milliseconds(10)) }; Issue.record("OCR did not settle")
    }
    private func started(_ service: OCRProbe) async {
        for _ in 0..<500 { if await service.calls > 0 { return }; try? await Task.sleep(for: .milliseconds(10)) }; Issue.record("OCR provider did not start")
    }
}

private actor OCRProbe: OCRRecognizing {
    let documents: [OCRDocument]
    let replacement: OCRDocument?
    var failOnce: Set<URL>
    var held: Bool
    var calls = 0, active = 0, maximumActive = 0
    private var continuation: CheckedContinuation<Void, Never>?
    init(documents: [OCRDocument], failOnce: Set<URL> = [], held: Bool = false, replacement: OCRDocument? = nil) {
        self.documents = documents; self.failOnce = failOnce; self.held = held; self.replacement = replacement
    }
    func supportedLanguages() -> [String] { ["en-US"] }
    func recognize(_ url: URL, workspaceID: UUID, language: String, progress: @escaping @Sendable (OCRProgress) async -> Void) async throws -> OCRDocument {
        calls += 1; active += 1; maximumActive = max(maximumActive, active); defer { active -= 1 }
        if held { await withCheckedContinuation { continuation = $0 } }
        if failOnce.remove(url) != nil { throw OCRFailure("Injected OCR failure") }
        guard let doc = replacement ?? documents.first(where: { $0.source.url == url }) else { throw OCRFailure("No fixture document") }; return doc
    }
    func release() { held = false; continuation?.resume(); continuation = nil }
    func validate(_ source: OCRSource) throws { let reader = try OCRSourceReader(source.url, expected: source); try reader.verify() }
}
private actor OCRMemoryIndex: OCRIndexing {
    var saved: [OCRDocument] = []
    var cleared: Set<UUID> = []
    var failsClear = false
    var cancelAfterFirstCommit: Bool
    init(cancelAfterFirstCommit: Bool = false) { self.cancelAfterFirstCommit = cancelAfterFirstCommit }
    func documents(in workspaceID: UUID) throws -> [OCRDocumentSummary] {
        try Task.checkCancellation()
        return saved.filter { $0.workspaceID == workspaceID }.map { OCRDocumentSummary(source: $0.source, pageCount: $0.pages.count, recognizedAt: $0.recognizedAt) }
    }
    func save(_ document: OCRDocument, in workspaceID: UUID) {
        saved.removeAll { $0.workspaceID == workspaceID && $0.source.key == document.source.key }; saved.append(document)
        if cancelAfterFirstCommit { cancelAfterFirstCommit = false; withUnsafeCurrentTask { $0?.cancel() } }
    }
    func search(_ query: String, in workspaceID: UUID) -> OCRSearchResult { OCRSearchResult(hits: [], totalMatches: 0, skippedDocuments: 0, searchedDocuments: 0) }
    func pageText(_ hit: OCRSearchHit, in workspaceID: UUID) -> String { "fixture" }
    func clear(_ workspaceID: UUID) throws {
        if failsClear { throw OCRFailure("Injected clear failure") }; saved.removeAll { $0.workspaceID == workspaceID }; cleared.insert(workspaceID)
    }
    func setClearFailure(_ value: Bool) { failsClear = value }
}
private actor OCRHeldIndex: OCRIndexing {
    let hit: OCRSearchHit
    var started = false
    private var continuation: CheckedContinuation<OCRSearchResult, Never>?
    init(hit: OCRSearchHit) { self.hit = hit }
    func documents(in workspaceID: UUID) -> [OCRDocumentSummary] { [] }
    func save(_ document: OCRDocument, in workspaceID: UUID) {}
    func search(_ query: String, in workspaceID: UUID) async -> OCRSearchResult { started = true; return await withCheckedContinuation { continuation = $0 } }
    func pageText(_ hit: OCRSearchHit, in workspaceID: UUID) -> String { "fixture" }
    func clear(_ workspaceID: UUID) {}
    func release() { continuation?.resume(returning: OCRSearchResult(hits: [hit], totalMatches: 1, skippedDocuments: 0, searchedDocuments: 1)); continuation = nil }
}
private struct OCRFixture: Sendable {
    let root: URL
    let workspace = UUID()
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderOCR-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    func url(_ name: String) -> URL { root.appendingPathComponent(name) }
    func remove() { try? FileManager.default.removeItem(at: root) }
    @discardableResult func file(_ name: String, _ contents: String) throws -> URL {
        let target = url(name); try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: target); return target
    }
    func document(name: String = "source.pdf", text: String = "Account 74391") throws -> OCRDocument {
        let source = try OCRSourceReader(file(name, "synthetic source"))
        return OCRDocument(workspaceID: workspace, source: source.source, kind: .pdf, recognizedAt: Date(), visionRevision: 3, languages: ["en-US"], pages: [OCRPage(number: 1, text: text, meanLineConfidence: 0.9)])
    }
    func raster(_ lines: [String]) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 1_200, height: 700, bitsPerComponent: 8, bytesPerRow: 4_800, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 700))
        let font = CTFontCreateWithName("Helvetica" as CFString, 56, nil)
        for (index, text) in lines.enumerated() {
            let string = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)])
            context.textPosition = CGPoint(x: 60, y: 580 - index * 100); CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        return try #require(context.makeImage())
    }
    func png(_ name: String, lines: [String]) throws -> URL {
        let output = try #require(CGImageDestinationCreateWithURL(url(name) as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, try raster(lines), nil); #expect(CGImageDestinationFinalize(output)); return url(name)
    }
    func pdf(_ name: String, pages: [[String]], locked: Bool = false) throws -> URL {
        var box = CGRect(x: 0, y: 0, width: 1_200, height: 700)
        let options = locked ? [kCGPDFContextUserPassword: "synthetic-password", kCGPDFContextOwnerPassword: "synthetic-owner"] as CFDictionary : nil
        let context = try #require(CGContext(url(name) as CFURL, mediaBox: &box, options))
        for lines in pages { context.beginPDFPage(nil); context.draw(try raster(lines), in: box); context.endPDFPage() }
        context.closePDF(); return url(name)
    }
    func tinyPDF() throws -> URL {
        let tiny = "0." + String(repeating: "0", count: 304) + "1"
        let objects = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 \(tiny) \(tiny)] /Resources << >> /Contents 4 0 R >>",
            "<< /Length 0 >>\nstream\n\nendstream"]
        var text = "%PDF-1.4\n", offsets: [Int] = []
        for (index, object) in objects.enumerated() { offsets.append(text.utf8.count); text += "\(index + 1) 0 obj\n\(object)\nendobj\n" }
        let xref = text.utf8.count
        text += "xref\n0 5\n0000000000 65535 f \n"
        for offset in offsets { text += String(format: "%010d 00000 n \n", offset) }
        text += "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return try file("tiny.pdf", text)
    }
    func attributes(_ url: URL) throws -> String {
        var value = stat(); guard lstat(url.path, &value) == 0 else { throw CocoaError(.fileReadUnknown) }
        return "\(value.st_dev)|\(value.st_ino)|\(value.st_mode)|\(value.st_size)|\(value.st_mtimespec)|\(value.st_ctimespec)|\(value.st_birthtimespec)"
    }
}
