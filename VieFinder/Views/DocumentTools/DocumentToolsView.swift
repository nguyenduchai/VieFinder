import SwiftUI

struct DocumentToolsView: View {
    @Bindable var model: DocumentToolsViewModel
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Advanced Document Tools").font(.title2)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.cancelAction).disabled(!model.canEdit).accessibilityIdentifier("closeDocumentTools")
            }
            Picker("Tool", selection: $model.tab) { ForEach(DocumentToolTab.allCases) { Text($0.localizedTitle).tag($0) } }
                .pickerStyle(.segmented).disabled(!model.canEdit).accessibilityIdentifier("documentToolTab")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.tab == .pdf { pdfControls } else { archiveControls }
                    Divider()
                    HStack {
                        Button("Choose Output Folder…") { Task { await model.chooseOutput() } }.accessibilityIdentifier("chooseDocumentOutput")
                        Text(model.outputFolder?.path ?? String(localized: "Choose an output folder before creating a derivative.")).font(.caption).textSelection(.enabled).accessibilityIdentifier("documentOutputFolder")
                    }.disabled(!model.canEdit)
                    if model.isBusy { HStack { ProgressView().controlSize(.small); Button("Cancel") { model.cancel() }.accessibilityIdentifier("cancelDocumentOperation") } }
                    if let failure = model.failure { Text(failure).foregroundStyle(.secondary).textSelection(.enabled).accessibilityIdentifier("documentToolError") }
                    Text(model.message).textSelection(.enabled).accessibilityIdentifier("documentToolMessage")
                    Text("All outputs use a new name; existing names are refused. Sources stay unchanged. PDF derivatives do not retain digital-signature validity. Forms, links, metadata and compression may differ; inspect the result. ZIP stores file data and directory names, not an Evidence-verified copy of metadata/resource forks. Extraction uses private modes and refuses links, unsafe paths and name aliases. No automatic opening, execution, download or replay.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(16).frame(width: 1_040, height: 700).interactiveDismissDisabled(!model.canEdit)
    }
    private var pdfControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(model.pdfInputs.count) PDF/image input(s) · \(model.pages.count) page(s) in output plan").accessibilityIdentifier("pdfPlanSummary")
                Spacer()
                Button("Add PDF / Images…") { Task { await model.addFiles(archive: false) } }.accessibilityIdentifier("addDocumentInputs")
                Button("Clear Inputs") { model.clearInputs() }.accessibilityIdentifier("clearDocumentInputs")
                Button("Load PDF / Images") { model.loadPages() }.disabled(model.pdfInputs.isEmpty).accessibilityIdentifier("loadDocumentPages")
            }
            Table(model.pages, selection: $model.pageSelection) {
                TableColumn("Input") { page in Text(page.input.url.lastPathComponent).help(page.input.url.path) }.width(min: 150, ideal: 220)
                TableColumn("Source page / frame") { page in Text(String(page.number)) }.width(130)
                TableColumn("Page") { page in Text(page.label) }.width(min: 180, ideal: 350)
                TableColumn("Added rotation") { page in Text("\(page.rotation)°") }.width(110)
            }.frame(height: 230).accessibilityIdentifier("documentPagePlan")
            HStack {
                Button("Select All Pages") { model.pageSelection = Set(model.pages.map(\.id)) }.accessibilityIdentifier("selectAllDocumentPages")
                Button("Move Up") { model.movePage(-1) }.disabled(model.pageSelection.count != 1).accessibilityIdentifier("moveDocumentPageUp")
                Button("Move Down") { model.movePage(1) }.disabled(model.pageSelection.count != 1).accessibilityIdentifier("moveDocumentPageDown")
                Button("Rotate 90°") { model.rotatePages() }.disabled(model.pageSelection.isEmpty).accessibilityIdentifier("rotateDocumentPages")
                Button("Remove from Plan") { model.removePages() }.disabled(model.pageSelection.isEmpty).accessibilityIdentifier("removeDocumentPages")
            }
            Text("Table order is output order. Remove affects the plan only. Image frames use a 4,000-pixel longest edge and a combined 40-megapixel raster budget per export. Limits: 100 inputs, 256 MiB combined input, 2,000 pages; password-protected PDFs are refused.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("New PDF name", text: $model.pdfName).accessibilityIdentifier("documentPDFName")
                Button("Export All Pages") { model.exportPDF() }.disabled(model.pages.isEmpty || model.outputFolder == nil).accessibilityIdentifier("exportDocumentPDF")
                Button("Export Selected Pages") { model.exportPDF(selectedOnly: true) }.disabled(model.pageSelection.isEmpty || model.outputFolder == nil).accessibilityIdentifier("extractDocumentPages")
            }
            HStack {
                TextField("New split folder name", text: $model.splitName).accessibilityIdentifier("documentSplitName")
                Button("Split Each Page") { model.exportPDF(split: true) }.disabled(model.pages.isEmpty || model.outputFolder == nil).accessibilityIdentifier("splitDocumentPDF")
            }
        }.disabled(!model.canEdit)
    }
    private var archiveControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.archiveURL?.lastPathComponent ?? String(localized: "Choose a ZIP, TAR or GZIP archive")).accessibilityIdentifier("documentArchiveSource")
                Spacer()
                Button("Choose Archive…") { Task { await model.addFiles(archive: true) } }.accessibilityIdentifier("chooseDocumentArchive")
                Button("Browse Archive") { model.browseArchive() }.disabled(model.archiveURL == nil).accessibilityIdentifier("browseDocumentArchive")
            }
            HStack {
                Button("Up") { model.upArchiveFolder() }.disabled(model.archiveFolder.isEmpty).accessibilityIdentifier("archiveFolderUp")
                Text("/" + model.archiveFolder).textSelection(.enabled).accessibilityIdentifier("archiveFolderPath")
                Spacer()
                Button("Open Folder") { model.openArchiveFolder() }.disabled(!model.canOpenArchiveFolder).accessibilityIdentifier("openArchiveFolder")
            }
            Table(model.archiveRows, selection: $model.archiveSelection) {
                TableColumn("Name") { member in Label(member.path.split(separator: "/").last.map(String.init) ?? member.path, systemImage: member.isDirectory ? "folder" : "doc").help(member.path) }.width(min: 220, ideal: 400)
                TableColumn("Type") { member in Text(member.isDirectory ? String(localized: "Folder") : String(localized: "File")) }.width(100)
                TableColumn("Declared size") { member in Text(member.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? String(localized: "Unavailable")) }.width(160)
            }.frame(height: 230).accessibilityIdentifier("documentArchiveTable")
            Text("\(model.snapshot?.members.count ?? 0) actual archive entries · \(model.snapshot?.format ?? "Not browsed")").accessibilityIdentifier("archiveEntrySummary")
            HStack {
                TextField("New extraction folder name", text: $model.extractName).accessibilityIdentifier("documentExtractName")
                Button("Extract Selected") { model.extract(all: false) }.disabled(model.archiveSelection.isEmpty || model.outputFolder == nil).accessibilityIdentifier("extractArchiveSelection")
                Button("Extract All") { model.extract(all: true) }.disabled(model.snapshot?.members.isEmpty != false || model.outputFolder == nil).accessibilityIdentifier("extractArchiveAll")
            }
            Divider()
            Text("Create ZIP from \(model.zipInputs.count) browser-selected file(s)/folder(s). Close this tool to change that selection.").accessibilityIdentifier("zipInputSummary")
            HStack {
                TextField("New ZIP name", text: $model.zipName).accessibilityIdentifier("documentZIPName")
                Button("Create ZIP") { model.createZIP() }.disabled(model.zipInputs.isEmpty || model.outputFolder == nil).accessibilityIdentifier("createDocumentZIP")
            }
            Text("ZIP/TAR/GZIP only; no encrypted archives, RAR or 7z. Limits: 8 GiB archive input, 10,000 entries, 64 path components, 4 GiB declared/actual expanded data. A standalone GZIP's size is checked during extraction. Choose ZIP output outside any input folder.")
                .font(.caption).foregroundStyle(.secondary)
        }.disabled(!model.canEdit)
    }
}
