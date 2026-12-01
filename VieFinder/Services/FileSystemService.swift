import Foundation

/// Phase 1 deliberately exposes no filesystem mutation APIs.
protocol FileSystemProviding: Sendable {
    func contents(of url: URL) async throws -> [FileItem]
    func contents(of url: URL, showHiddenFiles: Bool) async throws -> [FileItem]
}

extension FileSystemProviding {
    func contents(of url: URL, showHiddenFiles: Bool) async throws -> [FileItem] { try await contents(of: url) }
}

/// Synchronous Foundation metadata reads run on this actor's executor, not the UI.
actor FileSystemService: FileSystemProviding {
    /// Fresh single-entry metadata for a selected search result, without listing
    /// its parent or reading contents. The caller validates the historical hit.
    func item(at url: URL) async throws -> FileItem {
        try Task.checkCancellation()
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        var fresh = url; fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .isSymbolicLinkKey,
            .fileSizeKey, .creationDateKey, .contentModificationDateKey, .contentTypeKey, .isHiddenKey, .isUbiquitousItemKey])
        var item = FileItem(url: url, name: url.lastPathComponent, fileExtension: url.pathExtension.isEmpty ? nil : url.pathExtension,
            isDirectory: values.isDirectory ?? false, size: values.fileSize.map(Int64.init), creationDate: values.creationDate,
            modificationDate: values.contentModificationDate, contentType: values.contentType?.identifier,
            isHidden: values.isHidden ?? false, isPackage: values.isPackage ?? false, isSymbolicLink: values.isSymbolicLink ?? false,
            metadataUnavailable: false)
        item.isRegularFile = values.isRegularFile == true
        if values.isUbiquitousItem == true {
            item.cloudState = (try? fresh.resourceValues(forKeys: CloudFileState.keys)).flatMap(CloudFileState.read) ?? .unknown
        }
        return item
    }
    func contents(of url: URL) async throws -> [FileItem] {
        try await contents(of: url, showHiddenFiles: false)
    }
    func contents(of url: URL, showHiddenFiles: Bool) async throws -> [FileItem] {
        guard url.isFileURL else {
            throw BrowserFailure(title: String(localized: "Unable to open folder"), reason: String(localized: "Enter a local folder path."), url: url)
        }
        try Task.checkCancellation()
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isPackage != true, values.isSymbolicLink != true else {
            throw BrowserFailure(title: String(localized: "Unable to browse this item"), reason: String(localized: "Choose a folder. Packages and symbolic links are opened with their default application."), url: url)
        }

        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .isSymbolicLinkKey,
            .fileSizeKey, .creationDateKey, .contentModificationDateKey, .contentTypeKey, .isHiddenKey, .isUbiquitousItemKey,
            .addedToDirectoryDateKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(keys), options: showHiddenFiles ? [] : [.skipsHiddenFiles]
        )
        var items: [FileItem] = []
        items.reserveCapacity(urls.count)
        for itemURL in urls {
            try Task.checkCancellation()
            // A disappearing/unreadable entry remains visible with unknown metadata.
            let metadata = try? itemURL.resourceValues(forKeys: keys)
            var item = FileItem(
                url: itemURL.standardizedFileURL, name: itemURL.lastPathComponent,
                fileExtension: itemURL.pathExtension.isEmpty ? nil : itemURL.pathExtension,
                isDirectory: metadata?.isDirectory ?? false,
                size: metadata?.fileSize.map(Int64.init), creationDate: metadata?.creationDate,
                modificationDate: metadata?.contentModificationDate,
                contentType: metadata?.contentType?.identifier, isHidden: metadata?.isHidden ?? false,
                isPackage: metadata?.isPackage ?? false, isSymbolicLink: metadata?.isSymbolicLink ?? false,
                metadataUnavailable: metadata == nil
            )
            item.isRegularFile = metadata?.isRegularFile == true
            item.dateAdded = metadata?.addedToDirectoryDate
            if metadata?.isUbiquitousItem == true {
                item.cloudState = (try? itemURL.resourceValues(forKeys: CloudFileState.keys)).flatMap(CloudFileState.read) ?? .unknown
            }
            items.append(item)
        }
        let sorted = items.sorted {
            if $0.isBrowsableDirectory != $1.isBrowsableDirectory { return $0.isBrowsableDirectory }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.url.path < $1.url.path : order == .orderedAscending
        }
        try Task.checkCancellation()
        return sorted
    }
}
