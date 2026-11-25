import Foundation
import Observation

struct EvidenceSource: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let url: URL
    var aliases: [URL]

    var isValid: Bool {
        !aliases.isEmpty && ([url] + aliases).allSatisfy {
            $0.isFileURL && $0.path.hasPrefix("/") && !$0.path.utf8.contains(0)
        }
    }
}

/// Fast UI hints use saved paths only. Filesystem canonicalization and final
/// mutation authorization are performed off MainActor by EvidenceAccessGuard.
@MainActor
@Observable
final class EvidenceProtection {
    private(set) var sources: [EvidenceSource] = []
    func replace(_ sources: [EvidenceSource]) { self.sources = sources }
    func source(containing url: URL) -> EvidenceSource? {
        sources.first { source in ([source.url] + source.aliases).contains { Self.contains($0, url) } }
    }
    func intersects(_ url: URL) -> Bool {
        sources.contains { source in ([source.url] + source.aliases).contains { Self.contains($0, url) || Self.contains(url, $0) } }
    }
    /// A thread-safe check for Undo planning: true for locations inside a protected source.
    var protectionCheck: @Sendable (URL) -> Bool {
        let roots = sources.flatMap { [$0.url] + $0.aliases }
        return { url in roots.contains { Self.contains($0, url) } }
    }
    nonisolated static func contains(_ root: URL, _ url: URL) -> Bool {
        // Conservative case/Unicode folding also closes alternate spellings on
        // case-insensitive volumes. It may overprotect a case-sensitive sibling.
        func parts(_ value: URL) -> [String] {
            value.standardizedFileURL.pathComponents.map { $0.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX")) }
        }
        return parts(url).starts(with: parts(root))
    }
}

enum EvidenceError: LocalizedError {
    case readOnly(URL), regularFilesOnly, changedSource, invalidHash, missingDestination
    var errorDescription: String? {
        switch self {
        case let .readOnly(url): String(localized: "EVIDENCE — READ ONLY: this action would change a protected source or its containing folder: \(url.path). Choose an unprotected destination.")
        case .regularFilesOnly: String(localized: "Copy as Evidence requires regular local files. Folders, packages, links and special files are not given a verification claim.")
        case .changedSource: String(localized: "The source changed during verification. The copy is not verified. Retain it for review and repeat from a stable source.")
        case .invalidHash: String(localized: "The hash provider returned an invalid SHA-256 result. Verification failed.")
        case .missingDestination: String(localized: "The copy service did not return its actual destination. Verification failed.")
        }
    }
}
