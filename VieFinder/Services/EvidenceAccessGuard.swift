import Foundation

/// Shared across every Workspace/window. No disk reads occur in UI hints.
actor EvidenceAccessGuard {
    let protection: EvidenceProtection
    init(protection: EvidenceProtection) { self.protection = protection }

    func makeSource(_ url: URL) throws -> EvidenceSource {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        var fresh = url; fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        guard values.isDirectory == true, values.isSymbolicLink != true, values.isPackage != true else { throw CocoaError(.fileReadUnsupportedScheme) }
        return EvidenceSource(url: url.standardizedFileURL, aliases: [canonical(url)])
    }

    func authorize(_ operation: FileOperation, destination: URL?) async throws {
        let sources = await protection.sources
        if operation.removesSource, let source = operation.source { try check(source, sources: sources, includingAncestors: true) }
        let directory: URL
        switch operation {
        case let .copy(_, to), let .move(_, to), let .newFolder(to, _): directory = to
        case let .duplicate(source), let .rename(source, _): directory = source.deletingLastPathComponent()
        case .trash: return
        }
        try check(directory, sources: sources, includingAncestors: false)
        if let destination { try check(destination, sources: sources, includingAncestors: true) }
    }

    func checkWrite(_ url: URL) async throws { try check(url, sources: await protection.sources, includingAncestors: true) }

    func forcesCopy(_ urls: [URL]) async -> Bool {
        let sources = await protection.sources
        return urls.contains { url in
            (try? check(url, sources: sources, includingAncestors: true)) == nil
        }
    }

    private func check(_ url: URL, sources: [EvidenceSource], includingAncestors: Bool) throws {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let candidates = [url.standardizedFileURL, canonical(url)]
        for source in sources {
            for root in [source.url] + source.aliases {
                let roots = [root.standardizedFileURL, canonical(root)]
                if candidates.contains(where: { item in roots.contains { root in
                    EvidenceProtection.contains(root, item) || (includingAncestors && EvidenceProtection.contains(item, root))
                } }) { throw EvidenceError.readOnly(url) }
            }
        }
    }

    private func canonical(_ url: URL) -> URL {
        var ancestor = url.standardizedFileURL, suffix: [String] = []
        while ancestor.path != "/", !FileManager.default.fileExists(atPath: ancestor.path) {
            suffix.append(ancestor.lastPathComponent); ancestor = ancestor.deletingLastPathComponent()
        }
        return suffix.reversed().reduce(ancestor.resolvingSymlinksInPath()) { $0.appendingPathComponent($1) }
    }
}

actor EvidenceFileOperationsService: FileOperationsProviding {
    private let service: any FileOperationsProviding
    private let guardService: EvidenceAccessGuard
    init(service: any FileOperationsProviding, guardService: EvidenceAccessGuard) {
        self.service = service; self.guardService = guardService
    }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        if choice != .skip && choice != .cancel { try await guardService.authorize(operation, destination: nil) }
        return try await service.perform(operation, choice: choice, expected: expected)
    }
    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult {
        if choice != .skip && choice != .cancel { try await guardService.authorize(operation, destination: nil) }
        return try await service.perform(operation, choice: choice, expected: expected, progress: progress)
    }

    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction {
        try await guardService.authorize(.copy(sources.first ?? destination, to: destination), destination: nil)
        let protectedSource = await guardService.forcesCopy(sources)
        return try await service.dropAction(for: sources, to: destination, forceCopy: forceCopy || protectedSource)
    }
}

/// Explicit hydration changes local storage; read-only metadata polling is unchanged.
actor EvidenceCloudFileService: CloudFileProviding {
    private let service: any CloudFileProviding
    private let guardService: EvidenceAccessGuard
    init(service: any CloudFileProviding, guardService: EvidenceAccessGuard) {
        self.service = service; self.guardService = guardService
    }
    func states(for urls: [URL]) async throws -> [URL: CloudFileState] { try await service.states(for: urls) }
    func requestDownload(at url: URL) async throws {
        try await guardService.checkWrite(url)
        try await service.requestDownload(at: url)
    }
}
