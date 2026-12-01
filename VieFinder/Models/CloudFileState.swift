import Foundation

/// Only public metadata determines status. A path under iCloud is not proof of sync state.
enum CloudFileState: Hashable, Sendable {
    case cloudOnly, downloading, availableLocally, downloadedNeedsUpdate, uploading, unknown
    case syncIssue(String)

    var title: String {
        switch self {
        case .cloudOnly: String(localized: "Cloud only")
        case .downloading: String(localized: "Downloading from iCloud")
        case .availableLocally: String(localized: "Available locally")
        case .downloadedNeedsUpdate: String(localized: "Local copy; update pending")
        case .uploading: String(localized: "Uploading to iCloud")
        case .unknown: String(localized: "iCloud status unavailable")
        case .syncIssue: String(localized: "Sync issue")
        }
    }
    var detail: String { if case let .syncIssue(reason) = self { return reason }; return title }

    /// SF Symbol for the status, in the spirit of Finder's iCloud badges.
    var symbolName: String {
        switch self {
        case .cloudOnly: "icloud.and.arrow.down"
        case .downloading: "arrow.down.circle"
        case .availableLocally: "checkmark.icloud"
        case .downloadedNeedsUpdate: "arrow.triangle.2.circlepath.icloud"
        case .uploading: "icloud.and.arrow.up"
        case .unknown: "icloud.slash"
        case .syncIssue: "exclamationmark.icloud"
        }
    }

    enum Emphasis: Sendable { case quiet, normal, active, attention }
    var emphasis: Emphasis {
        switch self {
        case .availableLocally, .unknown: .quiet
        case .cloudOnly, .downloadedNeedsUpdate: .normal
        case .downloading, .uploading: .active
        case .syncIssue: .attention
        }
    }
    /// Clicking a cloud-only item's badge asks macOS to download it, as in Finder.
    var canRequestDownload: Bool { self == .cloudOnly }

    static let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
        .ubiquitousItemIsDownloadingKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemDownloadingErrorKey,
        .ubiquitousItemUploadingErrorKey, .ubiquitousItemHasUnresolvedConflictsKey]

    static func read(_ values: URLResourceValues) -> Self? {
        from(isUbiquitous: values.isUbiquitousItem, status: values.ubiquitousItemDownloadingStatus,
             downloading: values.ubiquitousItemIsDownloading, uploading: values.ubiquitousItemIsUploading,
             error: values.ubiquitousItemDownloadingError?.localizedDescription ?? values.ubiquitousItemUploadingError?.localizedDescription,
             conflicts: values.ubiquitousItemHasUnresolvedConflicts)
    }

    static func from(isUbiquitous: Bool?, status: URLUbiquitousItemDownloadingStatus?, downloading: Bool?,
                     uploading: Bool?, error: String?, conflicts: Bool?) -> Self? {
        guard isUbiquitous == true else { return nil }
        if let error { return .syncIssue(error) }
        if conflicts == true { return .syncIssue(String(localized: "macOS reports unresolved iCloud conflicts. Resolve them in Finder or the document's application.")) }
        if uploading == true { return .uploading }
        if downloading == true { return .downloading }
        switch status {
        case .current: return .availableLocally
        case .downloaded: return .downloadedNeedsUpdate
        case .notDownloaded: return .cloudOnly
        default: return .unknown
        }
    }
}
