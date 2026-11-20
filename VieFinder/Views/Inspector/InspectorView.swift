import SwiftUI

struct InspectorView: View {
    let model: InspectorViewModel
    let items: [FileItem]
    var defaultHashAlgorithm: HashAlgorithm = .sha256

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Inspector").font(.headline)
                if items.count == 1 {
                    SelectedFilePreview(item: items[0])
                    HashInspectorView(item: items[0], defaultAlgorithm: defaultHashAlgorithm).id(items[0])
                }
                if let metadata = model.metadata {
                    ForEach(metadata.sections) { section in
                        GroupBox(section.title) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(section.fields) { field in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(field.name).font(.caption).foregroundStyle(.secondary)
                                        Text(field.value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                            // Recreate selectable Text's native accessibility wrapper when
                                            // its value changes; it otherwise caches old values on macOS.
                                            .id(field.value)
                                            .accessibilityLabel(field.name)
                                            .accessibilityValue(field.value)
                                            .accessibilityIdentifier("inspector-\(field.name)")
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.padding(4)
                        }
                    }
                    if model.isLoading { ProgressView("Reading metadata…").controlSize(.small) }
                    if let notice = metadata.notice { Text(notice).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
                } else {
                    Text(model.selectionCount > 1 ? String(localized: "\(model.selectionCount) items selected. Select one item to inspect its metadata.") : String(localized: "Select an item in the active pane to inspect it."))
                        .foregroundStyle(.secondary)
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 260, idealWidth: 290, maxWidth: 340)
        .background(.background)
        .accessibilityIdentifier("fileInspector")
        .task(id: items) { await model.inspect(items) }
    }
}
