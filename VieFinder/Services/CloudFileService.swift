import Foundation

protocol CloudFileProviding: Sendable {
    func states(for urls: [URL]) async throws -> [URL: CloudFileState]
    func requestDownload(at url: URL) async throws
}

/// macOS owns synchronization. This service neither reads content nor evicts files.
actor CloudFileService: CloudFileProviding {
    func states(for urls: [URL]) async throws -> [URL: CloudFileState] {
        var result: [URL: CloudFileState] = [:]
        for url in urls {
            try Task.checkCancellation()
            var fresh = url
            fresh.removeAllCachedResourceValues()
            if let values = try? fresh.resourceValues(forKeys: CloudFileState.keys), let state = CloudFileState.read(values) {
                result[url] = state
            }
        }
        return result
    }

    func requestDownload(at url: URL) async throws {
        try Task.checkCancellation()
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey])
        guard values.isUbiquitousItem == true else {
            throw BrowserFailure(title: String(localized: "Download unavailable"), reason: String(localized: "macOS does not identify this item as an iCloud item."), url: url)
        }
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
    }
}
