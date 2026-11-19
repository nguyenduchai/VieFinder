import Foundation
import Testing
@testable import CaseFinder

struct FileOperationsTests {
    @Test func copyMoveRenameAndDuplicatePreserveContents() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let service = f.service()
        let source = try f.file("Hồ sơ.txt", "original")
        let copy = try completed(await service.perform(.copy(source, to: f.destination)))
        #expect(try Data(contentsOf: source) == Data(contentsOf: copy))
        let renamed = try completed(await service.perform(.rename(copy, name: "Tên mới .txt")))
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(renamed.lastPathComponent == "Tên mới .txt")
        let duplicate = try completed(await service.perform(.duplicate(renamed)))
        #expect(duplicate.lastPathComponent == "Tên mới  copy.txt")
        let second = try completed(await service.perform(.duplicate(renamed)))
        #expect(second.lastPathComponent == "Tên mới  copy 2.txt")
        let moved = try completed(await service.perform(.move(source, to: f.destination)))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: moved, encoding: .utf8) == "original")
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).allSatisfy { !$0.hasPrefix(".casefinder-") })
    }

    @Test func conflictsNeverOverwriteWithoutAnExplicitDecision() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let service = f.service()
        let source = try f.file("file.txt", "new")
        let old = try f.file("Destination/file.txt", "old")
        let conflict = try conflict(await service.perform(.copy(source, to: f.destination)))
        #expect(conflict.canReplace)
        #expect(try String(contentsOf: old, encoding: .utf8) == "old")
        _ = try await service.perform(.copy(source, to: f.destination), choice: .skip)
        #expect(try String(contentsOf: old, encoding: .utf8) == "old")
        let kept = try completed(await service.perform(.copy(source, to: f.destination), choice: .keepBoth))
        #expect(kept.lastPathComponent == "file copy.txt")
        #expect(try String(contentsOf: old, encoding: .utf8) == "old")
        let result = try await service.perform(.copy(source, to: f.destination), choice: .replace, expected: conflict.stamp)
        guard case let .completed(destination, oldLocation) = result else { Issue.record("Replacement failed"); return }
        #expect(destination == old)
        #expect(try String(contentsOf: old, encoding: .utf8) == "new")
        #expect(try String(contentsOf: #require(oldLocation), encoding: .utf8) == "old")
        #expect(try String(contentsOf: source, encoding: .utf8) == "new")
    }

    @Test func staleReplacementDecisionRequiresAnotherConflict() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("file", "source")
        let old = try f.file("Destination/file", "before")
        let service = f.service()
        let first = try conflict(await service.perform(.copy(source, to: f.destination)))
        try Data("changed after dialog".utf8).write(to: old)
        let again = try conflict(await service.perform(.copy(source, to: f.destination), choice: .replace, expected: first.stamp))
        #expect(again.stamp != first.stamp)
        #expect(try String(contentsOf: old, encoding: .utf8) == "changed after dialog")
    }

    @Test func failedTrashDuringReplacementRollsBackCopyAndMove() async throws {
        for move in [false, true] {
            let f = try OperationFixture(); defer { f.remove() }
            let service = FileOperationsService(trash: { _ in throw CocoaError(.fileWriteNoPermission) })
            let source = try f.file("file", "new")
            let old = try f.file("Destination/file", "old")
            let operation: FileOperation = move ? .move(source, to: f.destination) : .copy(source, to: f.destination)
            let item = try conflict(await service.perform(operation))
            await #expect(throws: (any Error).self) { try await service.perform(operation, choice: .replace, expected: item.stamp) }
            #expect(try String(contentsOf: source, encoding: .utf8) == "new")
            #expect(try String(contentsOf: old, encoding: .utf8) == "old")
            #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path) == ["file"])
        }
    }

    @Test func folderReplaceIsWholeItemAndKeepsOldFolderRecoverable() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = f.root.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        _ = try f.file("Folder/new.txt", "new")
        try FileManager.default.createDirectory(at: f.destination.appendingPathComponent("Folder"), withIntermediateDirectories: false)
        _ = try f.file("Destination/Folder/old.txt", "old")
        let service = f.service()
        let item = try conflict(await service.perform(.copy(source, to: f.destination)))
        let result = try await service.perform(.copy(source, to: f.destination), choice: .replace, expected: item.stamp)
        guard case let .completed(destination, oldLocation) = result else { Issue.record("Replacement failed"); return }
        #expect(try FileManager.default.contentsOfDirectory(atPath: #require(destination).path) == ["new.txt"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: #require(oldLocation).path) == ["old.txt"])
    }

    @Test func sameItemAndDescendantOperationsAreSafe() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("file.txt", "data")
        let service = f.service()
        let item = try conflict(await service.perform(.copy(source, to: f.root)))
        #expect(!item.canReplace)
        _ = try conflict(await service.perform(.copy(source, to: f.root), choice: .replace, expected: item.stamp))
        _ = try completed(await service.perform(.move(source, to: f.root)))
        #expect(try String(contentsOf: source, encoding: .utf8) == "data")
        await #expect(throws: (any Error).self) { try await service.perform(.copy(f.root, to: f.destination)) }
        await #expect(throws: (any Error).self) { try await service.perform(.move(f.root, to: f.destination)) }
    }

    @Test func hardLinksCannotBeReplacedByTheSameEntry() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("file", "data")
        try FileManager.default.linkItem(at: source, to: f.destination.appendingPathComponent("file"))
        let item = try conflict(await f.service().perform(.copy(source, to: f.destination)))
        #expect(!item.canReplace)
    }

    @Test func brokenSymlinkCountsAsConflictAndCopyPreservesLinks() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("file", "data")
        let broken = f.destination.appendingPathComponent("file")
        try FileManager.default.createSymbolicLink(atPath: broken.path, withDestinationPath: "missing")
        _ = try conflict(await f.service().perform(.copy(source, to: f.destination)))
        let link = f.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        let copied = try completed(await f.service().perform(.copy(link, to: f.destination)))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: copied.path) == source.path)
        let brokenCopy = try completed(await f.service().perform(.duplicate(broken)))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: brokenCopy.path) == "missing")
    }

    @Test func caseOnlyRenameWorksAndInvalidNamesDoNotMutate() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("Name.txt", "data")
        let service = f.service()
        let result = try completed(await service.perform(.rename(source, name: "name.txt")))
        #expect(result.lastPathComponent == "name.txt")
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.root.path).contains("name.txt"))
        for name in ["", ".", "..", "a/b", "a:b", "a\0b"] {
            await #expect(throws: (any Error).self) { try await service.perform(.rename(result, name: name)) }
            await #expect(throws: (any Error).self) { try await service.perform(.newFolder(f.root, name: name)) }
        }
        #expect(try String(contentsOf: result, encoding: .utf8) == "data")
    }

    @Test func newFolderTrashMissingSourceAndCancellation() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let service = f.service()
        let folder = try completed(await service.perform(.newFolder(f.root, name: "Hồ sơ ")))
        #expect(folder.lastPathComponent == "Hồ sơ ")
        _ = try conflict(await service.perform(.newFolder(f.root, name: "Hồ sơ ")))
        let trashed = try completed(await service.perform(.trash(folder)))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(FileManager.default.fileExists(atPath: trashed.path))
        await #expect(throws: (any Error).self) { try await service.perform(.copy(folder, to: f.destination)) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.perform(.newFolder(f.root, name: "Cancelled"))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("Cancelled").path))
    }

    @Test func uniqueNamesAndDropSemantics() throws {
        let name = URL(fileURLWithPath: "/synthetic/folder.v1")
        #expect(FilenameConflictResolver.copyName(for: name, isDirectory: true, isPackage: false, number: 1) == "folder.v1 copy")
        #expect(FilenameConflictResolver.copyName(for: URL(fileURLWithPath: "/synthetic/.profile"), isDirectory: false, isPackage: false, number: 1) == ".profile copy")
        #expect(DropAction.suggested(sourceVolumes: ["A", "A"], destinationVolume: "A", forceCopy: false) == .move)
        #expect(DropAction.suggested(sourceVolumes: ["A", "B"], destinationVolume: "A", forceCopy: false) == .copy)
        #expect(DropAction.suggested(sourceVolumes: [nil], destinationVolume: nil, forceCopy: false) == .copy)
        #expect(DropAction.suggested(sourceVolumes: ["A"], destinationVolume: "A", forceCopy: true) == .copy)
        let parent = URL(fileURLWithPath: "/synthetic/folder")
        #expect(FilenameConflictResolver.independentSources([parent, parent.appendingPathComponent("a"), parent]) == [parent])
    }

    @Test func unwritableDestinationLeavesSourceIntact() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("file", "data")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: f.destination.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.destination.path) }
        await #expect(throws: (any Error).self) { try await f.service().perform(.move(source, to: f.destination)) }
        #expect(try String(contentsOf: source, encoding: .utf8) == "data")
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.destination.path).isEmpty)
    }

    @Test func realDeviceIdentityPlansSameVolumeAndOptionCopy() async throws {
        let f = try OperationFixture(); defer { f.remove() }
        let source = try f.file("file", "data")
        #expect(try await f.service().dropAction(for: [source], to: f.destination, forceCopy: false) == .move)
        #expect(try await f.service().dropAction(for: [source], to: f.destination, forceCopy: true) == .copy)
    }

    private func completed(_ result: FileOperationResult) throws -> URL {
        guard case let .completed(url, _) = result else { throw CocoaError(.fileWriteUnknown) }
        return try #require(url)
    }
    private func conflict(_ result: FileOperationResult) throws -> FileConflict {
        guard case let .conflict(item) = result else { throw CocoaError(.fileWriteUnknown) }
        return item
    }
}

private struct OperationFixture {
    let root: URL
    var destination: URL { root.appendingPathComponent("Destination") }
    var trash: URL { root.appendingPathComponent("TestTrash") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderOperations-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
    }
    func file(_ path: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        try Data(text.utf8).write(to: url)
        return url
    }
    func service() -> FileOperationsService {
        let trash = trash
        return FileOperationsService(trash: { url in
            let target = trash.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        })
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}
