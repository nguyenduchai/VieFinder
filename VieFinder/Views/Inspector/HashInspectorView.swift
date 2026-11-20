import SwiftUI

struct HashInspectorView: View {
    let item: FileItem
    @State private var model = HashViewModel()
    var defaultAlgorithm: HashAlgorithm = .sha256

    var body: some View {
        GroupBox("Hash") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Algorithm", selection: $model.algorithm) {
                    ForEach(HashAlgorithm.allCases) { Text($0.title).tag($0) }
                }.disabled(model.isRunning).accessibilityIdentifier("hashAlgorithm")
                if model.algorithm == .md5 {
                    Text("MD5 is for compatibility only. Use SHA-256 for primary integrity checks.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if HashViewModel.canHash(item) {
                    HStack {
                        Button("Calculate") { model.request() }.disabled(model.isRunning)
                            .accessibilityIdentifier("calculateHash")
                        if model.isRunning {
                            Button("Cancel") { model.cancel() }.accessibilityIdentifier("cancelHash")
                        }
                    }
                } else {
                    Text(item.canReadContent ? String(localized: "Select one regular file to calculate its hash.") : String(localized: "Use Download from iCloud and wait for a confirmed local copy."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                if model.isRunning {
                    ProgressView(value: model.progress?.fraction ?? 0).accessibilityLabel("Hash progress")
                    if let progress = model.progress {
                        Text("\(ByteCountFormatter.string(fromByteCount: progress.completedBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: progress.totalBytes, countStyle: .file))")
                            .font(.caption).monospacedDigit().accessibilityIdentifier("hashProgress")
                    }
                }
                if let result = model.result {
                    Text(result.algorithm.title).font(.caption).foregroundStyle(.secondary)
                    Text(result.hex).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).id(result.hex)
                        .accessibilityLabel("Hash value").accessibilityValue(result.hex).accessibilityIdentifier("hashValue")
                    Text("Calculated \(result.calculatedAt.formatted(date: .abbreviated, time: .standard)). Recalculate after changes.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Copy Hash") { model.copyHash() }.accessibilityIdentifier("copyHash")
                }
                if let message = model.message {
                    Text(message).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("hashMessage")
                }
            }.padding(4).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: model.requestID) {
            if let request = model.requestID { await model.calculate(item, request: request) }
        }
        .onAppear { model.algorithm = defaultAlgorithm }
        .onDisappear { model.cancel() }
    }
}
