import SwiftUI

struct TransferQueueView: View {
    let manager: TransferManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Transfer Queue", systemImage: "arrow.left.arrow.right").font(.headline)
                Text("\(manager.tasks.filter(\.isPending).count) pending · Up to \(manager.maximumConcurrentTransfers) at once")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear Completed") { manager.clearCompleted() }
                    .disabled(!manager.tasks.contains { $0.status == .completed })
                    .accessibilityIdentifier("clearCompletedTransfers")
            }
            if manager.tasks.isEmpty {
                Text("No transfers this session. Copy, Move and Duplicate add items here.")
                    .foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(manager.tasks) { task in row(task) }
                    }
                }.frame(maxHeight: 180)
            }
        }.padding(12).background { if !CaseGlass.isAvailable { Rectangle().fill(.background) } }
    }

    private func row(_ task: TransferTask) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(task.operation.localizedTitle + " · " + (task.sources.first?.lastPathComponent ?? String(localized: "Items")) + " — " + task.origin).fontWeight(.medium)
                    Text(task.status.title).foregroundStyle(.secondary)
                        .accessibilityIdentifier("transferStatus-" + task.id.uuidString)
                }
                Text((task.actualDestination ?? task.destination).path).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help((task.actualDestination ?? task.destination).path)
                if task.stage == .verifying && task.isPending {
                    ProgressView("Comparing source and destination data-fork hashes…").controlSize(.small)
                } else if let total = task.totalBytes {
                    if total > 0 {
                        ProgressView(value: Double(min(task.completedBytes, total)), total: Double(total))
                    }
                    Text(String(localized: "\(bytes(task.completedBytes)) / \(bytes(total)) · \(bytes(Int64(min(Double(Int64.max), task.bytesPerSecond))))/s · data bytes"))
                        .font(.caption).monospacedDigit().accessibilityIdentifier("transferBytes-" + task.id.uuidString)
                } else {
                    Text(task.status == .queued ? String(localized: "Waiting") : String(localized: "Byte count unavailable; metadata or rename work has no byte stream"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(task.detail).font(.caption).textSelection(.enabled).id(task.detail)
                    .accessibilityIdentifier("transferDetail-" + task.id.uuidString)
            }
            Spacer(minLength: 0)
            if task.isPending {
                Button("Cancel Transfer") { manager.cancel(task.id) }.accessibilityIdentifier("cancelTransfer-" + task.id.uuidString)
            } else if task.canRetry {
                Button("Retry") { Task { await manager.retry(task.id) } }
                    .disabled(!manager.canRetry(task.id))
                    .help(String(localized: "Show \(task.origin) in its Workspace window and finish pending dialogs before Retry."))
                    .accessibilityIdentifier("retryTransfer-" + task.id.uuidString)
            }
        }.accessibilityElement(children: .contain)
    }
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
}
