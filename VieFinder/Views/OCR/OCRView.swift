import SwiftUI

struct OCRView: View {
    @Bindable var model: OCRViewModel
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("OCR & Indexed Text").font(.title2)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.cancelAction).disabled(model.isBusy).accessibilityIdentifier("closeOCR")
            }
            ScrollView {
            VStack(alignment: .leading, spacing: 10) {
            Text("\(model.inputs.count) selected document(s) · \(model.documents.count) indexed document(s) in this Workspace")
                .foregroundStyle(.secondary).accessibilityIdentifier("ocrSummary")
            HStack {
                Picker("Language", selection: $model.language) {
                    Text("Automatic (Vietnamese / English when available)").tag("")
                    ForEach(model.languages, id: \.self) { code in Text(code).tag(code) }
                }.frame(maxWidth: 460).disabled(model.isBusy).accessibilityIdentifier("ocrLanguage")
                Button("Queue Selected") { model.enqueue() }.disabled(!model.canQueue).accessibilityIdentifier("enqueueOCR")
                Button("Start OCR") { model.start() }.disabled(model.isBusy || !model.hasQueued).accessibilityIdentifier("startOCR")
                if model.isBusy { ProgressView().controlSize(.small) }
                Button("Cancel All") { model.cancelAll() }.disabled(!model.isBusy && !model.hasQueued).accessibilityIdentifier("cancelAllOCR")
            }
            if model.inputs.isEmpty {
                Text("Close this tool, select PDF or image documents in a pane, then reopen it to queue them. You can search an existing index now.")
                    .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("ocrNoInputs")
            }
            if model.inputs.count > 100 { Text("Select at most 100 documents per queue command.").font(.caption).foregroundStyle(.secondary) }
            Table(model.jobs) {
                TableColumn("Document") { job in Text(job.url.lastPathComponent).help(job.url.path) }.width(min: 160, ideal: 240)
                TableColumn("Status") { job in Text(job.state.localizedTitle) }.width(90)
                TableColumn("Progress / Result") { job in Text(job.detail).help(job.detail) }.width(min: 220, ideal: 400)
                TableColumn("Actions") { job in
                    HStack {
                        if job.state == .queued || job.state == .running || job.state == .cancelling {
                            Button("Cancel") { model.cancel(job.id) }.accessibilityIdentifier("cancelOCR-\(job.id)")
                        } else if job.state == .failed || job.state == .cancelled {
                            Button("Retry") { model.retry(job.id) }.disabled(model.isBusy).accessibilityIdentifier("retryOCR-\(job.id)")
                        }
                    }
                }.width(90)
            }.frame(height: 135).accessibilityIdentifier("ocrQueue")
            HStack {
                Button("Clear Finished Queue Rows") { model.clearFinished() }.accessibilityIdentifier("clearFinishedOCR")
                Spacer()
                Button("Clear Workspace OCR Index…") { model.confirmClear = true }.disabled(model.isBusy).accessibilityIdentifier("clearOCRIndex")
            }
            Divider()
            HStack {
                TextField("Search recognized text in this Workspace", text: $model.query).accessibilityIdentifier("ocrQuery")
                Button("Search Index") { model.search() }.disabled(model.isBusy || model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("searchOCRIndex")
                Button("Read Page Text") { model.readPage() }.disabled(model.isBusy || model.selectedHit == nil).accessibilityIdentifier("readOCRPage")
                Button("Show in Pane") { model.showInPane() }.disabled(model.isBusy || model.selectedHit == nil).accessibilityIdentifier("revealOCRResult")
            }
            Table(model.result?.hits ?? [], selection: $model.selection) {
                TableColumn("Document") { hit in Text(hit.source.url.lastPathComponent).help(hit.source.url.path) }.width(min: 180, ideal: 230)
                TableColumn("Page / Frame") { hit in Text(String(hit.page)) }.width(90)
                TableColumn("Recognized snippet") { hit in Text(hit.snippet).lineLimit(3).help(hit.snippet) }.width(min: 360, ideal: 600)
            }.frame(height: 150).accessibilityIdentifier("ocrResults")
            if let hit = model.selectedHit {
                Text("\(hit.source.url.path) · Page/Frame \(hit.page) · OCR recorded \(hit.recognizedAt.formatted())")
                    .font(.caption).textSelection(.enabled).accessibilityIdentifier("ocrSelection")
            }
            if let text = model.pageText {
                ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(height: 100).accessibilityIdentifier("ocrPageText")
            }
            if let failure = model.failure { Text(failure).foregroundStyle(.secondary).textSelection(.enabled).accessibilityIdentifier("ocrError") }
            Text(model.message).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("ocrMessage")
            Text("Local Apple Vision OCR only. The index stores recognized text and 1-based PDF page/image-frame numbers in private app data. Originals are kept. OCR can misread names and numbers: check the source page. Automatic language detection prioritizes Vietnamese/English when Vision supports them; choose another supported language explicitly. No queue replays on launch. Cancel waits for the current framework call/atomic write to settle.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("ocrSemantics")
            }
            }.accessibilityIdentifier("ocrContent")
        }.padding(16).frame(width: 1_040, height: 700).interactiveDismissDisabled(model.isBusy)
            .task { await model.load() }
            .alert("Clear this Workspace's OCR index?", isPresented: $model.confirmClear) {
                Button("Cancel", role: .cancel) {}
                Button("Clear OCR Index", role: .destructive) { model.clearIndex() }
            } message: { Text("Only locally recognized text and page mappings are removed. Source documents remain. Run OCR explicitly to rebuild the index.") }
    }
}
