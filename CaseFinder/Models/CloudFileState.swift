import Foundation

/// Only public metadata determines status. A path under iCloud is not proof of sync state.
enum CloudFileState: Hashable, Sendable {
    case cloudOnly, downloading, availableLocally, downloadedNeedsUpdate, uploading, unknown
    case syncIssue(String)

    var title: String {
        switch self {
        case .cloudOnly: "Cloud only"
        case .downloading: "Downloading"
        case .availableLocally: "Available locally"
        case .downloadedNeedsUpdate: "Local copy; update pending"
        case .uploading: "Uploading"
        case .unknown: "iCloud status unavailable"
        case .syncIssue: "Sync issue"
        }
    }
    var detail: String { if case let .syncIssue(reason) = self { return reason }; return title }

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
        if conflicts == true { return .syncIssue("macOS reports unresolved iCloud conflicts. Resolve them in Finder or the document's application.") }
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
