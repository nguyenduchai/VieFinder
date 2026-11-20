import Darwin
import Foundation

/// App-private, per-document atomic indexes. Workspace/session serialization is
/// unchanged. No source bytes, executable queue or automatic work are stored.
actor OCRIndexStore: OCRIndexing {
    let root: URL
    init(root: URL = WorkspaceStore.defaultURL.deletingLastPathComponent().appendingPathComponent("indexes/ocr-v1", isDirectory: true)) { self.root = root }

    func documents(in workspaceID: UUID) throws -> [OCRDocumentSummary] {
        try files(workspaceID).map { url in
            try Task.checkCancellation()
            let document = try load(url, workspaceID)
            return OCRDocumentSummary(source: document.source, pageCount: document.pages.count, recognizedAt: document.recognizedAt)
        }.sorted { $0.source.url.path.localizedStandardCompare($1.source.url.path) == .orderedAscending }
    }
    func save(_ document: OCRDocument, in workspaceID: UUID) throws {
        try Task.checkCancellation(); try document.validate(for: workspaceID)
        let reader = try OCRSourceReader(document.source.url, expected: document.source); try reader.verify()
        let folder = directory(workspaceID)
        try requireDirectory(root, create: true); try requireDirectory(folder, create: true)
        let url = folder.appendingPathComponent(document.source.key + ".json")
        if try exists(url) == false, try files(workspaceID).count >= OCRLimits.documents {
            throw OCRFailure(String(localized: "This Workspace has reached 1,000 indexed documents. Clear its local index before adding more."))
        }
        let data = try JSONEncoder().encode(document)
        guard data.count <= OCRLimits.indexFileBytes else { throw OCRFailure(String(localized: "The encoded OCR document exceeds the 16 MiB index record limit.")) }
        try Task.checkCancellation(); try reader.verify()
        try data.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func search(_ query: String, in workspaceID: UUID) async throws -> OCRSearchResult {
        let query = try Self.query(query)
        var hits: [OCRSearchHit] = [], total = 0, skipped = 0, searched = 0
        for url in try files(workspaceID) {
            try Task.checkCancellation()
            let document = try load(url, workspaceID)
            // Searching reads private indexed text; only source metadata is
            // revalidated. Changed/unavailable sources never produce a hit.
            do { let reader = try OCRSourceReader(document.source.url, expected: document.source); try reader.verify() }
            catch { skipped += 1; continue }
            searched += 1
            for page in document.pages {
                try Task.checkCancellation()
                guard let range = page.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")) else { continue }
                total += 1
                if hits.count < OCRLimits.searchHits {
                    let start = page.text.index(range.lowerBound, offsetBy: -70, limitedBy: page.text.startIndex) ?? page.text.startIndex
                    let end = page.text.index(range.upperBound, offsetBy: 100, limitedBy: page.text.endIndex) ?? page.text.endIndex
                    let snippet = (start == page.text.startIndex ? "" : "…") + page.text[start..<end] + (end == page.text.endIndex ? "" : "…")
                    hits.append(OCRSearchHit(source: document.source, page: page.number, snippet: snippet, recognizedAt: document.recognizedAt))
                }
            }
            await Task.yield()
        }
        try Task.checkCancellation()
        return OCRSearchResult(hits: hits, totalMatches: total, skippedDocuments: skipped, searchedDocuments: searched)
    }
    func pageText(_ hit: OCRSearchHit, in workspaceID: UUID) throws -> String {
        try Task.checkCancellation()
        let document = try load(directory(workspaceID).appendingPathComponent(hit.source.key + ".json"), workspaceID)
        guard document.source == hit.source, document.recognizedAt == hit.recognizedAt,
              document.pages.indices.contains(hit.page - 1) else { throw OCRFailure(String(localized: "This index result changed. Search the index again.")) }
        let reader = try OCRSourceReader(hit.source.url, expected: hit.source); try reader.verify()
        return document.pages[hit.page - 1].text
    }
    func clear(_ workspaceID: UUID) throws {
        try Task.checkCancellation()
        let folder = directory(workspaceID)
        guard try exists(folder) else { return }
        try requireDirectory(root, create: false); try requireDirectory(folder, create: false)
        try FileManager.default.removeItem(at: folder)
    }
    private func directory(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func files(_ id: UUID) throws -> [URL] {
        let folder = directory(id)
        guard try exists(folder) else { return [] }
        try requireDirectory(root, create: false); try requireDirectory(folder, create: false)
        let values = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard values.count <= OCRLimits.documents,
              values.allSatisfy({ $0.pathExtension == "json" && $0.deletingPathExtension().lastPathComponent.count == 64 && $0.deletingPathExtension().lastPathComponent.allSatisfy { "0123456789abcdef".contains($0) } }) else {
            throw OCRFailure(String(localized: "The local OCR index directory is invalid. Clear this Workspace's index to rebuild it."))
        }
        return values.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    private func load(_ url: URL, _ workspaceID: UUID) throws -> OCRDocument {
        try autoreleasepool { try decodeRecord(url, workspaceID) }
    }
    private func decodeRecord(_ url: URL, _ workspaceID: UUID) throws -> OCRDocument {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size >= 0, info.st_size <= OCRLimits.indexFileBytes else { throw OCRFailure(String(localized: "The local OCR record is unavailable, invalid or too large.")) }
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? handle.close() }
        let data = try handle.read(upToCount: OCRLimits.indexFileBytes + 1) ?? Data()
        guard data.count <= OCRLimits.indexFileBytes else { throw OCRFailure(String(localized: "The local OCR record exceeds its size limit.")) }
        let document: OCRDocument
        do { document = try JSONDecoder().decode(OCRDocument.self, from: data); try document.validate(for: workspaceID) }
        catch { throw OCRFailure(String(localized: "Unable to read the local OCR index: ") + error.localizedDescription + String(localized: " Clear this Workspace's index to rebuild it.")) }
        guard document.source.key + ".json" == url.lastPathComponent else { throw OCRFailure(String(localized: "The OCR source identity does not match its local index record.")) }
        return document
    }
    private func requireDirectory(_ url: URL, create: Bool) throws {
        if create { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw OCRFailure(String(localized: "The app-private OCR index directory is unavailable or is a symbolic link.")) }
        if create { try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path) }
    }
    private func exists(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        if errno == ENOENT { return false }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
    private static func query(_ input: String) throws -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 512, value.rangeOfCharacter(from: .controlCharacters) == nil else { throw OCRFailure(String(localized: "Enter 1–512 characters of literal text without control characters.")) }
        return value
    }
}
