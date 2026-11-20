import SwiftUI

struct VerificationView: View {
    let operations: FileOperationsViewModel
    @State private var resultsExpanded = true
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let stage = operations.verificationStage {
                HStack {
                    Text(stage.localizedTitle).font(.headline)
                    Spacer()
                    Button("Cancel Verification") { operations.cancelVerification() }
                        .accessibilityIdentifier("cancelVerification")
                }
                if let value = operations.verificationProgress {
                    ProgressView(value: value.fraction)
                    Text("\(value.completedBytes) / \(value.totalBytes) bytes").font(.caption).foregroundStyle(.secondary)
                } else { ProgressView().controlSize(.small) }
            }
            if !operations.verificationRecords.isEmpty {
                DisclosureGroup("Verification results (\(operations.verificationRecords.count))", isExpanded: $resultsExpanded) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(operations.verificationRecords) { record in
                                VStack(alignment: .leading, spacing: 3) {
                                    Label(record.status.localizedTitle + " — " + record.source.lastPathComponent,
                                          systemImage: record.status == .verified ? "checkmark.shield" : "exclamationmark.triangle")
                                        .font(.headline).accessibilityIdentifier("verificationResult")
                                    Text(record.detail)
                                    Text("Source: \(record.source.path)")
                                    Text("Recorded \(record.verifiedAt.formatted(date: .abbreviated, time: .standard))")
                                    Text("Destination\(record.copyCommitted ? "" : " (requested; no confirmed copy)"): \(record.destination.path)")
                                    Text("Source SHA-256: \(record.sourceHash ?? String(localized: "Unavailable"))")
                                    Text("Destination SHA-256: \(record.destinationHash ?? String(localized: "Unavailable"))")
                                }.font(.caption).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 120)
                    HStack {
                        Text("Export Verification Report").font(.caption)
                        ForEach(VerificationReportFormat.allCases, id: \.self) { format in
                            Button(format.rawValue.uppercased()) { Task { await operations.exportVerification(format) } }
                                .disabled(!operations.isAvailable)
                                .accessibilityIdentifier("exportVerification" + format.rawValue.uppercased())
                        }
                    }
                }
            }
        }.padding(10)
    }
}
