import Foundation

enum StorageLocation: Sendable { case local, iCloud, otherCloud }

/// Classification is deliberately limited to public iCloud metadata and known
/// account-relative provider roots. It does not claim to discover every sync tool.
struct StorageLocationClassifier: Sendable {
    let homeDirectory: URL?

    func location(of url: URL) -> StorageLocation {
        let canonical = Self.canonicalURL(url)
        if let homeDirectory {
            let roots: [(String, StorageLocation)] = [
                ("Library/Mobile Documents", .iCloud), ("Library/CloudStorage", .otherCloud),
                ("Dropbox", .otherCloud), ("Google Drive", .otherCloud), ("OneDrive", .otherCloud)
            ]
            for (path, kind) in roots {
                let root = Self.canonicalURL(homeDirectory.appendingPathComponent(path))
                if canonical.pathComponents.starts(with: root.pathComponents) { return kind }
            }
        }
        // Checking ancestors covers new destination names that do not exist yet.
        var ancestor = canonical
        while true {
            if (try? ancestor.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true { return .iCloud }
            if ancestor.path == "/" { break }
            let parent = ancestor.deletingLastPathComponent().standardizedFileURL
            if parent.path == ancestor.path { break }
            ancestor = parent
        }
        return .local
    }

    private static func canonicalURL(_ url: URL) -> URL {
        // Foundation does not always resolve a symlink ancestor if the final
        // component does not exist. Resolve the existing prefix first.
        var ancestor = url.standardizedFileURL
        var suffix: [String] = []
        while ancestor.path != "/", !FileManager.default.fileExists(atPath: ancestor.path) {
            suffix.append(ancestor.lastPathComponent)
            ancestor = ancestor.deletingLastPathComponent().standardizedFileURL
        }
        return suffix.reversed().reduce(ancestor.resolvingSymlinksInPath()) { $0.appendingPathComponent($1) }
    }
}

/// Wrap the existing operation service rather than duplicate its safety engine.
/// A fresh check precedes every perform, including after a conflict decision.
actor StoragePolicyService: FileOperationsProviding {
    private let service: any FileOperationsProviding
    private let classify: @Sendable (URL) -> StorageLocation
    private var policy: StoragePolicy

    init(service: any FileOperationsProviding, policy: StoragePolicy,
         classify: @escaping @Sendable (URL) -> StorageLocation) {
        self.service = service; self.policy = policy; self.classify = classify
    }

    func setPolicy(_ policy: StoragePolicy) { self.policy = policy }

    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        if choice != .skip && choice != .cancel { try check(operation) }
        return try await service.perform(operation, choice: choice, expected: expected)
    }

    func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?, progress: @escaping TransferProgressHandler) async throws -> FileOperationResult {
        if choice != .skip && choice != .cancel { try check(operation) }
        return try await service.perform(operation, choice: choice, expected: expected, progress: progress)
    }

    func dropAction(for sources: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction {
        try check(.copy(sources.first ?? destination, to: destination))
        return try await service.dropAction(for: sources, to: destination, forceCopy: forceCopy)
    }

    func checkWrite(_ url: URL) throws { try check(.newFolder(url.deletingLastPathComponent(), name: url.lastPathComponent)) }

    private func check(_ operation: FileOperation) throws {
        guard policy != .unrestricted else { return }
        let directory: URL
        switch operation {
        case let .copy(_, destination), let .move(_, destination), let .newFolder(destination, _): directory = destination
        case let .rename(source, _), let .duplicate(source): directory = source.deletingLastPathComponent()
        case .trash: return
        }
        let location = classify(directory)
        guard location != .local, !(policy == .iCloudAllowed && location == .iCloud) else { return }
        throw BrowserFailure(title: String(localized: "Storage policy blocked this operation"),
            reason: String(localized: "This Workspace uses \(policy.title). The destination is a recognized cloud location. No item was written there. Choose a local destination, or explicitly change this Workspace’s Storage Policy in the Workspace menu."), url: directory)
    }
}
