import Foundation

protocol BookmarkProviding: Sendable {
    func create(for url: URL) async throws -> Data
    func resolve(_ data: Data) async throws -> (url: URL, stale: Bool)
}

actor BookmarkService: BookmarkProviding {
    func create(for url: URL) async throws -> Data {
        try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    func resolve(_ data: Data) async throws -> (url: URL, stale: Bool) {
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        return (url, stale)
    }
}
