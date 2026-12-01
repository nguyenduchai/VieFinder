import Foundation
import UniformTypeIdentifiers

struct FileItem: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let fileExtension: String?
    let isDirectory: Bool
    let size: Int64?
    let creationDate: Date?
    let modificationDate: Date?
    let contentType: String?
    let isHidden: Bool
    let isPackage: Bool
    let isSymbolicLink: Bool
    let metadataUnavailable: Bool

    var cloudState: CloudFileState? = nil
    var isRegularFile = false
    /// When the item was placed in its folder (Finder's "Date Added").
    var dateAdded: Date? = nil

    var canPreviewInline: Bool {
        isRegularFile && canReadContent && !isDirectory && !isSymbolicLink && !metadataUnavailable &&
        size.map { (0...64 * 1024 * 1024).contains($0) } == true
    }

    var isBrowsableDirectory: Bool {
        isDirectory && !isPackage && !isSymbolicLink && !metadataUnavailable
    }

    var kind: String {
        if metadataUnavailable { return String(localized: "Metadata unavailable") }
        if isSymbolicLink { return String(localized: "Symbolic Link") }
        if isBrowsableDirectory { return String(localized: "Folder") }
        return contentType.flatMap { UTType($0)?.localizedDescription } ?? String(localized: "File")
    }

    var formattedSize: String {
        guard !isDirectory, let size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

extension FileItem {
    /// Selection alone must not materialize a cloud placeholder. Explicit download
    /// remains the Phase 6 command. Uploading alone does not establish download
    /// availability; unknown/combined states stay conservative.
    var canReadContent: Bool {
        cloudState == nil || cloudState == .availableLocally || cloudState == .downloadedNeedsUpdate
    }
}
