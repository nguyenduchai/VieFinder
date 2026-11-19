import Darwin
import Foundation

enum VerificationReportFormat: String, CaseIterable, Sendable { case txt, csv }

actor VerificationReportService {
    func data(_ records: [VerificationRecord], format: VerificationReportFormat) -> Data {
        let headers = ["File Name", "Source Path", "Destination Path", "Size", "Creation Date", "Modification Date", "Source SHA-256", "Destination SHA-256", "Verification Result", "Verification Time", "Application Version", "Copy Committed", "Detail"]
        func date(_ value: Date?) -> String { value?.ISO8601Format() ?? "Unavailable" }
        let rows = records.map { record in
            [record.source.lastPathComponent, record.source.path, record.destination.path, record.size.map(String.init) ?? "Unavailable",
             date(record.creationDate), date(record.modificationDate), record.sourceHash ?? "Unavailable", record.destinationHash ?? "Unavailable",
             record.status.rawValue, date(record.verifiedAt), record.applicationVersion, record.copyCommitted ? "Yes" : "No", record.detail]
        }
        let text: String
        switch format {
        case .csv:
            func field(_ value: String) -> String {
                // Quoting alone does not prevent spreadsheet formula execution.
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let safe = trimmed.first.map { "=+-@".contains($0) } == true ? "'" + value : value
                return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            text = ([headers] + rows).map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        case .txt:
            func field(_ value: String) -> String {
                value.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? "\\u{\(String($0.value, radix: 16))}" : String($0) }.joined()
            }
            text = "CaseFinder Verification Report\nHistorical verification at the recorded time; app-level protection is not a hardware write blocker or a claim of legal evidentiary value.\n\n" + rows.map { row in
                zip(headers, row).map { "\($0): \(field($1))" }.joined(separator: "\n")
            }.joined(separator: "\n\n") + "\n"
        }
        return Data(text.utf8)
    }

    func write(_ records: [VerificationRecord], format: VerificationReportFormat, to url: URL,
               guardService: EvidenceAccessGuard, policy: StoragePolicyService?) async throws {
        try await guardService.checkWrite(url)
        try await policy?.checkWrite(url)
        let bytes = data(records, format: format)
        // A Save panel grants the selected file, not arbitrary siblings. Ask
        // Foundation for an owned replacement directory on the target volume.
        let stage = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                               appropriateFor: url, create: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stage.path)
        defer { try? FileManager.default.removeItem(at: stage) }
        let payload = stage.appendingPathComponent("report")
        try bytes.write(to: payload)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: payload.path)
        try await guardService.checkWrite(url)
        try await policy?.checkWrite(url)
        // Atomic replacement changes the directory entry, never a symlink's target.
        guard Darwin.rename(payload.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
