import Foundation
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class DocumentToolsViewModel {
    let zipInputs: [URL]
    private let pdf: any PDFToolsProviding
    private let archives: any ArchiveProviding
    private let access: any FolderAccessProviding
    private let session: FileOperationSession
    private let picker: @MainActor (Bool) async -> [URL]
    private let unavailable: @MainActor (URL) -> URL?
    private let didWrite: @MainActor (URL) async -> Void
    private var worker: Task<Void, Never>?
    private var scopes: [URL] = []
    private(set) var pdfInputs: [URL]
    private(set) var pages: [DocumentPage] = []
    private(set) var snapshot: ArchiveSnapshot?
    private(set) var archiveURL: URL?
    private(set) var outputFolder: URL?
    private(set) var isBusy = false
    private(set) var isChoosing = false
    private(set) var failure: String?
    private(set) var message = String(localized: "Load PDF/images or browse an archive explicitly. Originals remain unchanged.")
    private(set) var lastOutput: URL?
    var tab: DocumentToolTab
    var pageSelection: Set<UUID> = []
    var archiveSelection: Set<String> = []
    var archiveFolder = "" { didSet { archiveSelection = [] } }
    var pdfName = "Combined.pdf"
    var splitName = String(localized: "Split Pages")
    var zipName = "Archive.zip"
    var extractName = String(localized: "Extracted Archive")
    var canEdit: Bool { !isBusy && !isChoosing }
    var archiveRows: [ArchiveMember] { snapshot?.children(of: archiveFolder) ?? [] }
    var canOpenArchiveFolder: Bool { archiveSelection.count == 1 && archiveRows.contains { archiveSelection.contains($0.id) && $0.isDirectory } }

    init(inputs: [URL], tab: DocumentToolTab, pdf: any PDFToolsProviding, archives: any ArchiveProviding,
         access: any FolderAccessProviding, session: FileOperationSession,
         picker: @escaping @MainActor (Bool) async -> [URL] = { _ in [] },
         unavailable: @escaping @MainActor (URL) -> URL? = { _ in nil },
         didWrite: @escaping @MainActor (URL) async -> Void = { _ in }) {
        zipInputs = inputs; self.tab = tab; self.pdf = pdf; self.archives = archives; self.access = access
        self.session = session; self.picker = picker; self.unavailable = unavailable; self.didWrite = didWrite
        pdfInputs = inputs.filter { $0.pathExtension.lowercased() == "pdf" || UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
        archiveURL = inputs.first { ["zip", "tar", "gz", "tgz"].contains($0.pathExtension.lowercased()) }
    }
    func addFiles(archive: Bool) async {
        guard canEdit else { return }; isChoosing = true; defer { isChoosing = false }
        let urls = await picker(archive)
        for url in urls where url.startAccessingSecurityScopedResource() { scopes.append(url) }
        if archive {
            guard let url = urls.first else { return }
            archiveURL = url; snapshot = nil; archiveFolder = ""; message = String(localized: "Archive chosen. Press Browse Archive; no extraction starts automatically.")
        } else {
            for url in urls where !pdfInputs.contains(url) { pdfInputs.append(url) }
            pages = []; pageSelection = []; message = String(localized: "Inputs changed. Load PDF / Images to review a fresh page plan.")
        }
    }
    func chooseOutput() async {
        guard canEdit else { return }; isChoosing = true; defer { isChoosing = false }
        if let url = await access.chooseFolder(startingAt: outputFolder ?? pdfInputs.first?.deletingLastPathComponent()) { outputFolder = url }
    }
    func loadPages() {
        guard canEdit else { return }; pages = []; pageSelection = []
        let urls = pdfInputs
        run(roots: urls) {
            let value = try await self.pdf.inspect(urls); try Task.checkCancellation()
            self.pages = value; self.message = String(localized: "\(value.count) page(s) loaded. Review order and rotations before exporting a new derivative.")
        }
    }
    func clearInputs() { guard canEdit else { return }; pdfInputs = []; pages = []; pageSelection = [] }
    func rotatePages() {
        guard canEdit else { return }
        for index in pages.indices where pageSelection.contains(pages[index].id) { pages[index].rotation = (pages[index].rotation + 90) % 360 }
    }
    func removePages() { guard canEdit else { return }; pages.removeAll { pageSelection.contains($0.id) }; pageSelection = [] }
    func movePage(_ delta: Int) {
        guard canEdit, pageSelection.count == 1, let index = pages.firstIndex(where: { pageSelection.contains($0.id) }), pages.indices.contains(index + delta) else { return }
        pages.swapAt(index, index + delta)
    }
    func exportPDF(split: Bool = false, selectedOnly: Bool = false) {
        guard canEdit, let outputFolder else { return }
        let plan = selectedOnly ? pages.filter { pageSelection.contains($0.id) } : pages
        guard !plan.isEmpty else { return }
        let name = split ? splitName : pdfName
        run(mutation: true, roots: plan.map(\.input.url) + [outputFolder]) {
            let url = try await self.pdf.export(plan, directory: outputFolder, name: name, split: split) { [weak model = self] in await model?.update($0) }
            self.lastOutput = url; self.message = String(localized: "Created: \(url.path). Originals kept.")
            await Task { @MainActor in await self.didWrite(url) }.value
        }
    }
    func browseArchive() {
        guard canEdit, let archiveURL else { return }; snapshot = nil; archiveFolder = ""
        run(roots: [archiveURL]) {
            let value = try await self.archives.inspect(archiveURL); try Task.checkCancellation()
            self.snapshot = value; self.message = String(localized: "\(value.members.count) archive entries listed (\(value.format)). Nothing extracted. Listing does not establish content integrity.")
        }
    }
    func openArchiveFolder() {
        guard canEdit, canOpenArchiveFolder, let path = archiveSelection.first else { return }; archiveFolder = path
    }
    func upArchiveFolder() { guard canEdit else { return }; archiveFolder = archiveFolder.split(separator: "/").dropLast().joined(separator: "/") }
    func extract(all: Bool) {
        guard canEdit, let snapshot, let outputFolder else { return }
        let selected = all ? Set(snapshot.members.map(\.path)) : archiveSelection
        guard !selected.isEmpty else { return }
        let name = extractName
        run(mutation: true, roots: [snapshot.input.url, outputFolder]) {
            let url = try await self.archives.extract(snapshot, selected: selected, directory: outputFolder, name: name) { [weak model = self] in await model?.update($0) }
            self.lastOutput = url; self.message = String(localized: "Extracted to new folder: \(url.path). Source archive kept.")
            await Task { @MainActor in await self.didWrite(url) }.value
        }
    }
    func createZIP() {
        guard canEdit, let outputFolder, !zipInputs.isEmpty else { return }
        let inputs = zipInputs, name = zipName
        run(mutation: true, roots: inputs + [outputFolder]) {
            let url = try await self.archives.createZIP(inputs, directory: outputFolder, name: name) { [weak model = self] in await model?.update($0) }
            self.lastOutput = url; self.message = String(localized: "Created ZIP: \(url.path). Source data kept.")
            await Task { @MainActor in await self.didWrite(url) }.value
        }
    }
    func cancel() { worker?.cancel(); if isBusy { message = String(localized: "Cancelling; waiting for current framework IO, staging cleanup and refresh…") } }
    func release() { guard canEdit else { return }; scopes.forEach { $0.stopAccessingSecurityScopedResource() }; scopes = [] }
    func storageDidUnmount(_ root: URL) {
        let urls = zipInputs + pdfInputs + [archiveURL, outputFolder].compactMap { $0 }
        if urls.contains(where: { storageContains(root, $0) }) { cancel(); pages = []; snapshot = nil; failure = String(localized: "A relevant volume disconnected. Reconnect, reload and retry explicitly.") }
    }
    private func update(_ value: String) { if isBusy { message = value } }
    private func run(mutation: Bool = false, roots: [URL], body: @escaping @MainActor () async throws -> Void) {
        guard canEdit else { return }
        if mutation, !session.begin() { failure = String(localized: "Another file operation is still active."); return }
        isBusy = true; failure = nil; lastOutput = nil
        worker = Task(priority: .utility) { [self] in
            let scoped = Set(roots + roots.map { $0.deletingLastPathComponent() }).filter { $0.startAccessingSecurityScopedResource() }
            defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() }; if mutation { session.end() }; isBusy = false; worker = nil }
            do {
                for url in roots { if let root = unavailable(url) { throw FileBrowserViewModel.volumeFailure(root, at: url) } }
                try await body()
            } catch is CancellationError { message = String(localized: "Cancelled. No incomplete derivative was published; originals kept.") }
            catch { failure = error.localizedDescription; message = String(localized: "Operation incomplete. Existing sources and outputs were kept.") }
        }
    }
}
