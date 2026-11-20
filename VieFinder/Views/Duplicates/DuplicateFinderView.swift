import SwiftUI

struct DuplicateFinderView: View {
    @Bindable var model: DuplicateFinderViewModel
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Duplicate Finder").font(.title2)
                Spacer()
                Text("Read only").foregroundStyle(.secondary)
                Button("Done", action: dismiss).keyboardShortcut(.cancelAction).disabled(model.isChoosing).accessibilityIdentifier("closeDuplicateFinder")
            }
            HStack {
                Text(model.root?.path ?? String(localized: "No folder selected")).lineLimit(1).truncationMode(.middle)
                    .help(model.root?.path ?? String(localized: "Choose a folder")).accessibilityIdentifier("duplicateRoot")
                Spacer()
                Button("Choose Folder…") { Task { await model.choose() } }.disabled(model.isBusy || model.isChoosing).accessibilityIdentifier("chooseDuplicateRoot")
            }
            HStack {
                Picker("Mode", selection: $model.mode) {
                    ForEach(DuplicateDetectionMode.allCases) { Text($0.localizedTitle).tag($0) }
                }.frame(width: 300).disabled(model.isBusy || model.isChoosing).accessibilityIdentifier("duplicateMode")
                Button("Find Duplicates") { model.find() }.disabled(!model.canFind).accessibilityIdentifier("findDuplicates")
                if model.isBusy { Button("Cancel") { model.cancel() }.accessibilityIdentifier("cancelDuplicateScan") }
            }
            if let result = model.result {
                Text("Groups: \(result.groups.count) · Files in groups: \(model.rows.count) · Regular paths scanned: \(result.filesScanned) · Files hashed: \(result.filesHashed)")
                    .font(.caption).accessibilityIdentifier("duplicateCounts")
                Text(String(localized: "\(result.aliasesOmitted) hard-link aliases and \(result.nonregularOmitted) links/special items omitted. Recorded: ") + result.completedAt.formatted())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Table(model.rows, selection: $model.selection) {
                TableColumn("Group") { row in Text(String(row.groupNumber)) }.width(55)
                TableColumn("Relative path") { row in Text(row.entry.relativePath).help(row.entry.relativePath) }.width(min: 220, ideal: 300)
                TableColumn("Size") { row in Text(ByteCountFormatter.string(fromByteCount: row.entry.stamp.size, countStyle: .file)) }.width(90)
                TableColumn("Modified") { row in Text(row.entry.modified.formatted(date: .numeric, time: .standard)) }.width(145)
                TableColumn("Result") { row in Text(row.sha256 == nil ? String(localized: "Candidate only") : String(localized: "SHA-256 matches")) }.width(140)
            }.accessibilityIdentifier("duplicateTable")
            if let row = model.rows.first(where: { model.selection.contains($0.id) }), let root = model.result?.root {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "\(model.selection.count) selected · ") + root.appendingPathComponent(row.entry.relativePath).path)
                        .lineLimit(2).textSelection(.enabled).accessibilityIdentifier("duplicateSelection")
                    if let hash = row.sha256 {
                        Text(String(localized: "SHA-256: ") + hash).font(.caption).monospaced().textSelection(.enabled).accessibilityIdentifier("duplicateDigest")
                    } else { Text("Candidate only. Contents have not been hashed.").font(.caption).accessibilityIdentifier("duplicateCandidateNotice") }
                }.frame(maxHeight: 75)
            }
            if let value = model.progress {
                Text(value.message).font(.callout).accessibilityIdentifier("duplicateProgressMessage")
                if let hash = value.hash {
                    ProgressView(value: hash.fraction) { Text("File \(value.fileIndex) / \(value.fileCount) · \(hash.completedBytes) / \(hash.totalBytes) bytes") }
                } else { ProgressView().controlSize(.small) }
            }
            if let error = model.failure { Text(error).foregroundStyle(.secondary).textSelection(.enabled).id(error).accessibilityIdentifier("duplicateError") }
            Text(model.message).font(.callout).foregroundStyle(.secondary).id(model.message).accessibilityIdentifier("duplicateMessage")
            Text("Review files manually. No automatic selection or deletion. Exact checks same-size files regardless of name. Hidden entries and package contents are included; links are not followed. Results are historical, not a locked snapshot.")
                .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("duplicateSemantics")
        }.padding(16).frame(minWidth: 900, minHeight: 500)
    }
}
