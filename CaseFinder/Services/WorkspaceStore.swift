import Foundation

protocol WorkspaceStoring: Sendable {
    func load() async throws -> WorkspaceArchive?
    func save(_ archive: WorkspaceArchive) async throws
}

/// Serial, atomic, local-only persistence. A failed/unsupported load never enables
/// automatic replacement of the original file.
actor WorkspaceStore: WorkspaceStoring {
    let url: URL
    private var writable = false
    private var preMigrationData: Data?

    init(url: URL) { self.url = url }

    nonisolated static var defaultURL: URL {
        let directory = URL.applicationSupportDirectory.appendingPathComponent(AppIdentity.loggingSubsystem, isDirectory: true)
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["CASEFINDER_UI_TEST_WORKSPACE_ID"], UUID(uuidString: id) != nil {
            return directory.appendingPathComponent("UITests/\(id)/workspaces.json")
        }
        if NSClassFromString("XCTestCase") != nil {
            return directory.appendingPathComponent("UnitTestHost/workspaces.json")
        }
        #endif
        return directory.appendingPathComponent("workspaces.json")
    }

    func load() async throws -> WorkspaceArchive? {
        writable = false
        preMigrationData = nil
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            writable = true
            return nil
        }
        let archive = try JSONDecoder().decode(WorkspaceArchive.self, from: data)
        try archive.validate()
        if archive.version < 4 { preMigrationData = data }
        writable = true
        return archive
    }

    func save(_ archive: WorkspaceArchive) async throws {
        guard writable else { throw WorkspaceStoreError.invalidData }
        try archive.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(archive)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if archive.version >= 4, let original = preMigrationData {
            // Preserve exact legacy bytes/bookmarks before the first v4 write.
            // A failed backup keeps the original archive and blocks migration.
            let backup = directory.appendingPathComponent("workspaces.pre-v4-\(UUID().uuidString).json")
            try original.write(to: backup, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            preMigrationData = nil
        }
        try data.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
