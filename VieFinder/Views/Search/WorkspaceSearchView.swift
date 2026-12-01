import SwiftUI

struct WorkspaceSearchView: View {
    @Bindable var workspaces: WorkspaceViewModel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Search", systemImage: "magnifyingglass").font(.headline)
                Spacer()
                Button("Done") { workspaces.closeSearch() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeWorkspaceSearch")
            }.padding(12).background(.bar)
            Divider()
            HStack(spacing: 0) {
                if let model = workspaces.fileSearch {
                    FileSearchView(model: model)
                    if workspaces.inspectorVisible {
                        Divider()
                        if let hit = model.selectedHit {
                            SearchResultInspector(url: hit.url) { try await FileSearchService().validate(hit) }.id(hit.id)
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
    let validate: @Sendable () async throws -> Void
    @State private var item: FileItem?
    @State private var failure: String?
    @State private var model = InspectorViewModel()
    var body: some View {
        Group {
            if let item { InspectorView(model: model, items: [item]) }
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
