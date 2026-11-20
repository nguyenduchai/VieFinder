import SwiftUI

struct BatchRenameView: View {
    @Bindable var model: BatchRenameViewModel
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Batch Rename").font(.title2)
                Spacer()
                Button("Done", action: dismiss).disabled(model.isBusy).keyboardShortcut(.cancelAction).accessibilityIdentifier("closeBatchRename")
            }
            Text(String(localized: "\(model.count) selected · ") + (model.root?.path ?? ""))
                .lineLimit(1).truncationMode(.middle).help(model.root?.path ?? "").accessibilityIdentifier("batchRenameRoot")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    LabeledContent("Prefix") { TextField("Prefix", text: $model.rules.prefix).labelsHidden().accessibilityIdentifier("renamePrefix") }
                    LabeledContent("Suffix") { TextField("Suffix", text: $model.rules.suffix).labelsHidden().accessibilityIdentifier("renameSuffix") }
                }
                GridRow {
                    LabeledContent("Find (literal)") { TextField("Find (literal)", text: $model.rules.find).labelsHidden().accessibilityIdentifier("renameFind") }
                    LabeledContent("Replace with") { TextField("Replace with", text: $model.rules.replacement).labelsHidden().accessibilityIdentifier("renameReplacement") }
                }
                GridRow {
                    Toggle("Original filename", isOn: $model.rules.keepOriginal).accessibilityIdentifier("renameOriginal")
                    Toggle("Preserve extension", isOn: $model.rules.preserveExtension).accessibilityIdentifier("renameExtension")
                }
                GridRow {
                    HStack {
                        Toggle("Counter", isOn: $model.rules.useCounter).accessibilityIdentifier("renameCounter")
                        Text("Start")
                        TextField("Start", text: $model.rules.counterStart).labelsHidden().frame(minWidth: 35).accessibilityIdentifier("renameCounterStart")
                        Text("Step")
                        TextField("Step", text: $model.rules.counterStep).labelsHidden().frame(minWidth: 35).accessibilityIdentifier("renameCounterStep")
                        Text("Width")
                        TextField("Width", text: $model.rules.counterWidth).labelsHidden().frame(minWidth: 35).accessibilityIdentifier("renameCounterWidth")
                    }
                    Picker("Date (UTC)", selection: $model.rules.dateSource) {
                        ForEach(RenameDateSource.allCases) { Text($0.localizedTitle).tag($0) }
                    }.accessibilityIdentifier("renameDate")
                }
            }.disabled(!model.canEdit)
            HStack {
                Button("Preview") { model.makePreview() }.disabled(!model.canPreview).accessibilityIdentifier("previewBatchRename")
                Button("Apply") { model.apply() }.disabled(!model.canApply).accessibilityIdentifier("applyBatchRename")
                Button("Undo Batch") { model.undo() }.disabled(!model.canUndo).accessibilityIdentifier("undoBatchRename")
                if model.isBusy {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { model.cancel() }.accessibilityIdentifier("cancelBatchRename")
                }
            }
            if model.journal != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Recorded changed paths (Undo available until Done):").font(.headline)
                        ForEach(model.remainingPaths, id: \.self) { Text($0.path).font(.caption).textSelection(.enabled) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minHeight: 130, maxHeight: .infinity).accessibilityIdentifier("batchRenameRemaining")
            } else {
                Table(model.preview?.rows ?? []) {
                    TableColumn("Original name") { row in Text(row.original).help(row.original).textSelection(.enabled) }.width(min: 220, ideal: 280)
                    TableColumn("New name") { row in Text(row.proposed).help(row.proposed).textSelection(.enabled) }.width(min: 220, ideal: 280)
                    TableColumn("Review") { row in Text(row.issue ?? (row.changes ? String(localized: "Ready") : String(localized: "Unchanged"))).help(row.issue ?? "") }
                }.frame(minHeight: 130).accessibilityIdentifier("batchRenameTable")
            }
            Text(model.message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).id(model.message).accessibilityIdentifier("batchRenameMessage")
            if let failure = model.failure, failure != model.message {
                Text(failure).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).id(failure).accessibilityIdentifier("batchRenameError")
            }
            Text("Order: filename (UTF-8). Composition: prefix + original/date/counter joined by _ + suffix + extension. Date: yyyy-MM-dd, UTC. Targets must be free. Undo requires unchanged entries and free original names; it ends when this sheet closes.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(16).frame(minWidth: 920, minHeight: 520)
            .interactiveDismissDisabled(model.isBusy)
    }
}
