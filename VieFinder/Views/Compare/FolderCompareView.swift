import SwiftUI

struct FolderCompareView: View {
    @Bindable var model: FolderCompareViewModel
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Compare Folders").font(.title2)
                Spacer()
                Text("Read only").foregroundStyle(.secondary)
                Button("Done", action: dismiss).keyboardShortcut(.cancelAction).disabled(model.isChoosing).accessibilityIdentifier("closeFolderCompare")
            }
            folderRow(String(localized: "Left"), model.leftRoot, left: true)
            folderRow(String(localized: "Right"), model.rightRoot, left: false)
            HStack {
                Button("Compare Metadata") { model.compare() }.disabled(!model.canCompare).accessibilityIdentifier("compareMetadata")
                Button("Calculate hash for differences") { model.hash(differences: true) }
                    .disabled(model.isBusy || model.isChoosing || model.differenceHashRows.isEmpty).accessibilityIdentifier("hashCompareDifferences")
                Button("SHA-256 Selected Pairs") { model.hash(differences: false) }
                    .disabled(model.isBusy || model.isChoosing || model.selectedHashRows.isEmpty).accessibilityIdentifier("hashCompareSelection")
                if model.isBusy { Button("Cancel") { model.cancel() }.accessibilityIdentifier("cancelFolderCompare") }
            }
            HStack {
                Picker("Show", selection: $model.filter) {
                    Text("All").tag(nil as FolderCompareStatus?)
                    ForEach(FolderCompareStatus.allCases) { Text($0.localizedTitle).tag(Optional($0)) }
                }.frame(width: 220).accessibilityIdentifier("compareFilter")
                Text(FolderCompareStatus.allCases.map { status in String(localized: "\(status.localizedTitle): \(model.rows.filter { $0.status == status }.count)") }.joined(separator: " · "))
                    .font(.caption).accessibilityIdentifier("compareCounts")
            }
            Table(model.visibleRows, selection: $model.selection) {
                TableColumn("Relative path") { row in Text(row.relativePath).help(row.relativePath) }.width(min: 180, ideal: 250)
                TableColumn("Result") { row in Label(row.status.localizedTitle, systemImage: row.status.symbol) }.width(110)
                TableColumn("Left size") { row in Text(size(row.left?.size)) }.width(85)
                TableColumn("Right size") { row in Text(size(row.right?.size)) }.width(85)
                TableColumn("Left modified") { row in Text(date(row.left?.modified)) }.width(135)
                TableColumn("Right modified") { row in Text(date(row.right?.modified)) }.width(135)
            }.accessibilityIdentifier("comparisonTable")
            if let row = model.rows.first(where: { model.selection.contains($0.id) }) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.relativePath + ": " + row.detail).textSelection(.enabled).id(row.detail).accessibilityIdentifier("compareDetail")
                    if let time = row.hashedAt { Text(String(localized: "SHA-256 recorded: ") + time.formatted()).font(.caption) }
                    if let left = row.leftSHA256, let right = row.rightSHA256 {
                        Text(String(localized: "Left SHA-256: ") + left + String(localized: "\nRight SHA-256: ") + right).font(.caption).monospaced().textSelection(.enabled).accessibilityIdentifier("compareDigests")
                    }
                }.frame(maxHeight: 100)
            }
            if let value = model.progress {
                Text(value.message).font(.callout).accessibilityIdentifier("compareProgressMessage")
                if let hash = value.hash { ProgressView(value: hash.fraction) { Text("\(hash.completedBytes) / \(hash.totalBytes) bytes") } }
                else { ProgressView().controlSize(.small) }
            }
            if let failure = model.failure { Text(failure).foregroundStyle(.secondary).textSelection(.enabled).id(failure).accessibilityIdentifier("compareError") }
            if let time = model.comparison?.scannedAt { Text(String(localized: "Metadata snapshot: ") + time.formatted()).font(.caption).foregroundStyle(.secondary) }
            Text(model.message).font(.callout).foregroundStyle(.secondary).id(model.message).accessibilityIdentifier("compareMessage")
            Text("Same (metadata) is not proof of equal contents. Hidden entries and package contents are included; links are not followed. Folder rows describe entry type, not aggregate child equality.")
                .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("compareSemantics")
        }.padding(20).frame(minWidth: 1000, idealWidth: 1100, minHeight: 500)
    }
    private func folderRow(_ title: String, _ url: URL?, left: Bool) -> some View {
        HStack {
            Text(title).frame(width: 45, alignment: .leading)
            Text(url?.path ?? String(localized: "No folder selected")).lineLimit(1).truncationMode(.middle).help(url?.path ?? String(localized: "Choose a folder"))
                .accessibilityIdentifier(left ? "compareLeftPath" : "compareRightPath")
            Spacer()
            Button(String(localized: "Choose \(title)…")) { Task { await model.choose(left: left) } }
                .disabled(model.isBusy || model.isChoosing).accessibilityIdentifier(left ? "chooseCompareLeft" : "chooseCompareRight")
        }
    }
    private func size(_ value: Int64?) -> String { value.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—" }
    private func date(_ value: Date?) -> String { value?.formatted(date: .numeric, time: .standard) ?? "—" }
}
