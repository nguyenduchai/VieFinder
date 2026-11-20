import SwiftUI

struct WorkspaceSearchView: View {
    @Bindable var workspaces: WorkspaceViewModel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Workspace Search", systemImage: "magnifyingglass").font(.headline)
                Picker("Search provider", selection: Binding(get: { workspaces.searchMode }, set: workspaces.selectSearchMode)) {
                    ForEach(WorkspaceSearchMode.allCases) { Text($0.localizedTitle).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 390)
                    .disabled(workspaces.fileSearch?.canEdit != true || workspaces.indexedSearch?.isBusy == true)
                    .accessibilityIdentifier("workspaceSearchMode")
                Spacer()
                Button("Done") { workspaces.closeSearch() }
                    .disabled(workspaces.fileSearch?.isSaving == true || workspaces.indexedSearch?.isBusy == true)
                    .accessibilityIdentifier("closeWorkspaceSearch")
            }.padding(12).background(.bar)
            Divider()
            HStack(spacing: 0) {
                if workspaces.searchMode == .filenames, let model = workspaces.fileSearch {
                    FileSearchView(model: model, dismiss: workspaces.closeSearch, embedded: true)
                    if workspaces.inspectorVisible {
                        Divider()
                        if let hit = model.selectedHit {
                            SearchResultInspector(url: hit.url, defaultHashAlgorithm: workspaces.library.settings.defaultHashAlgorithm) { try await FileSearchService().validate(hit) }.id(hit.id)
                        } else { searchInspectorEmpty }
                    }
                } else if let model = workspaces.indexedSearch {
                    IndexedSearchResultsView(model: model)
                    if workspaces.inspectorVisible {
                        Divider()
                        if let hit = model.selectedHit {
                            SearchResultInspector(url: hit.source.url, defaultHashAlgorithm: workspaces.library.settings.defaultHashAlgorithm) { try await OCRService().validate(hit.source) }.id(hit.id)
                        } else { searchInspectorEmpty }
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("workspaceSearch")
    }
    private var searchInspectorEmpty: some View {
        Text("Select a result to preview and inspect it.").foregroundStyle(.secondary).padding(12)
            .frame(minWidth: 260, idealWidth: 290, maxWidth: 340, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SearchResultInspector: View {
    let url: URL
    let defaultHashAlgorithm: HashAlgorithm
    let validate: @Sendable () async throws -> Void
    @State private var item: FileItem?
    @State private var failure: String?
    @State private var model = InspectorViewModel()
    var body: some View {
        Group {
            if let item { InspectorView(model: model, items: [item], defaultHashAlgorithm: defaultHashAlgorithm) }
            else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Inspector").font(.headline)
                    if let failure { Text(failure).foregroundStyle(.secondary).textSelection(.enabled) }
                    else { ProgressView("Checking selected result…").controlSize(.small) }
                }.padding(12).frame(minWidth: 260, idealWidth: 290, maxWidth: 340, maxHeight: .infinity, alignment: .topLeading)
            }
        }.task(id: url) {
            item = nil; failure = nil
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try await validate(); try Task.checkCancellation()
                let value = try await FileSystemService().item(at: url)
                try Task.checkCancellation(); item = value
            } catch is CancellationError { }
            catch { failure = error.localizedDescription }
        }
    }
}

private struct IndexedSearchResultsView: View {
    @Bindable var model: OCRViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search the Workspace's indexed text", text: $model.query)
                    .onSubmit { model.search() }.accessibilityIdentifier("centralOCRQuery")
                Button("Search Index") { model.search() }.disabled(model.isBusy || model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("centralOCRSearch")
                if model.isBusy { ProgressView().controlSize(.small) }
                if model.isBusy { Button("Cancel") { model.cancelAll() }.accessibilityIdentifier("centralOCRCancel") }
            }
            Text("\(model.documents.count) indexed document(s). Only explicitly indexed content is searched; no folders are scanned or downloaded.")
                .font(.caption).foregroundStyle(.secondary)
            Table(model.result?.hits ?? [], selection: $model.selection) {
                TableColumn("Document") { hit in Text(hit.source.url.lastPathComponent).help(hit.source.url.path) }.width(min: 150, ideal: 220)
                TableColumn("Page / Frame") { hit in Text(String(hit.page)) }.width(85)
                TableColumn("Recognized snippet") { hit in Text(hit.snippet).lineLimit(3).help(hit.snippet) }.width(min: 240, ideal: 480)
            }.accessibilityIdentifier("centralOCRResults")
            HStack {
                Button("Read Page Text") { model.readPage() }.disabled(model.isBusy || model.selectedHit == nil)
                    .accessibilityIdentifier("centralOCRRead")
                Button("Show in Pane") { model.showInPane() }.disabled(model.isBusy || model.selectedHit == nil)
                    .accessibilityIdentifier("centralOCRReveal")
            }
            if let hit = model.selectedHit { Text(hit.source.url.path + String(localized: " · Page/Frame \(hit.page)")).font(.caption).textSelection(.enabled) }
            if let text = model.pageText { ScrollView { Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 120).accessibilityIdentifier("centralOCRPageText") }
            if let error = model.failure { Text(error).foregroundStyle(.secondary).textSelection(.enabled).accessibilityIdentifier("centralOCRError") }
            Text(model.message).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("centralOCRMessage")
            Text("OCR may misread names and numbers. Check the indicated source page. Use Tools → OCR & Indexed Text to explicitly index selected documents.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(16).frame(minWidth: 620).task { await model.load() }
    }
}
