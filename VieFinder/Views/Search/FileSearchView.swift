import SwiftUI

struct FileSearchView: View {
    @Bindable var model: FileSearchViewModel
    let dismiss: () -> Void
    var embedded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !embedded { HStack {
                Text("Search").font(.title2)
                Spacer()
                Button("Done", action: dismiss).keyboardShortcut(.cancelAction).disabled(model.isSaving).accessibilityIdentifier("closeFileSearch")
            } }
            HStack {
                Picker("Scope", selection: $model.scope) { ForEach(FileSearchScope.allCases) { Text($0.localizedTitle).tag($0) } }
                    .frame(width: 255).accessibilityIdentifier("fileSearchScope")
                Text("\(model.roots.count) pane folder(s)").foregroundStyle(.secondary)
                    .help(model.roots.map(\.path).joined(separator: "\n")).accessibilityIdentifier("fileSearchRoots")
            }.disabled(!model.canEdit)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    LabeledContent("Filename contains") { TextField("Literal name", text: $model.form.filename).labelsHidden().accessibilityIdentifier("fileSearchName") }
                    LabeledContent("Extension") { TextField("e.g. pdf", text: $model.form.fileExtension).labelsHidden().accessibilityIdentifier("fileSearchExtension") }
                }
                GridRow {
                    LabeledContent("Minimum bytes") { TextField("No minimum", text: $model.form.minimumBytes).labelsHidden().accessibilityIdentifier("fileSearchMinimum") }
                    LabeledContent("Maximum bytes") { TextField("No maximum", text: $model.form.maximumBytes).labelsHidden().accessibilityIdentifier("fileSearchMaximum") }
                }
                GridRow {
                    HStack {
                        Toggle("Modified from (UTC)", isOn: $model.form.useFrom).accessibilityIdentifier("fileSearchUseFrom")
                        DatePicker("First day", selection: $model.form.fromDay, displayedComponents: .date).labelsHidden().disabled(!model.form.useFrom).accessibilityIdentifier("fileSearchFrom")
                    }
                    HStack {
                        Toggle("Through (UTC)", isOn: $model.form.useThrough).accessibilityIdentifier("fileSearchUseThrough")
                        DatePicker("Last day", selection: $model.form.throughDay, displayedComponents: .date).labelsHidden().disabled(!model.form.useThrough).accessibilityIdentifier("fileSearchThrough")
                    }
                }
            }.disabled(!model.canEdit).environment(\.timeZone, .gmt).environment(\.calendar, FileSearchQuery.calendar)
            HStack {
                Picker("Kind", selection: $model.form.kind) { ForEach(FileSearchKind.allCases) { Text($0.localizedTitle).tag($0) } }
                    .frame(width: 230).disabled(!model.canEdit).accessibilityIdentifier("fileSearchKind")
                Button("Search") { model.search() }.disabled(!model.canSearch).accessibilityIdentifier("runFileSearch")
                if model.isBusy {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { model.cancel() }.accessibilityIdentifier("cancelFileSearch")
                }
                Spacer()
                Button("Show in Pane") { model.showInPane() }.disabled(!model.canEdit || model.selectedHit == nil)
                    .help("Open the enclosing folder in the originating pane; select the item when visible.").accessibilityIdentifier("revealFileSearchResult")
            }
            HStack {
                TextField("Smart Folder name", text: $model.savedName).disabled(!model.canEdit).accessibilityIdentifier("smartFolderName")
                Button(model.savedID == nil ? String(localized: "Save Search") : String(localized: "Update Saved Search")) { model.save() }
                    .disabled(!model.canSave).accessibilityIdentifier("saveSmartFolder")
            }
            if model.roots.isEmpty {
                Text("No folder roots. Close Search and open a folder in a Workspace pane. You can still save a Workspace query now.")
                    .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("fileSearchNoRoots")
            }
            Table(model.hits, selection: $model.selection) {
                TableColumn("Name") { hit in Text(hit.name).help(hit.name) }.width(min: 180, ideal: 240)
                TableColumn("Kind") { hit in Text(hit.entry.kind.localizedTitle) }.width(90)
                TableColumn("Size") { hit in Text(hit.entry.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—") }.width(90)
                TableColumn("Modified (local)") { hit in Text(hit.entry.modified.formatted(date: .numeric, time: .shortened)) }.width(145)
                TableColumn("Path") { hit in Text(hit.url.path).help(hit.url.path) }.width(min: 220, ideal: 300)
            }.frame(minHeight: 130).accessibilityIdentifier("fileSearchResults")
            if let hit = model.selectedHit { Text(hit.url.path).lineLimit(2).textSelection(.enabled).accessibilityIdentifier("fileSearchSelection") }
            if let progress = model.progress {
                Text("Folder \(progress.rootIndex)/\(progress.rootCount): \(progress.root.path) · \(progress.entriesScanned) entries read")
                    .lineLimit(1).truncationMode(.middle).font(.caption).accessibilityIdentifier("fileSearchProgress")
            }
            if let error = model.failure { Text(error).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).id(error).accessibilityIdentifier("fileSearchError") }
            if let validation = model.validationMessage { Text(validation).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("fileSearchValidation") }
            Text(model.message).font(.callout).foregroundStyle(.secondary).id(model.message).accessibilityIdentifier("fileSearchMessage")
            Text("Filename matching ignores case and accents. Searches include hidden entries and package contents; links are listed, never followed. Size filters use regular-file bytes, without folder totals. Saved queries run only when you press Search. Results describe metadata at the recorded time; no content search, OCR or file changes.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("fileSearchSemantics")
        }.padding(16).frame(minWidth: embedded ? 620 : 1000, minHeight: embedded ? 500 : 570).interactiveDismissDisabled(model.isSaving)
    }
}
