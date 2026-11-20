import Darwin
import Foundation

/// Same-directory, exclusive renames. Every target must be free; no staging or overwrites.
/// Shares Evidence/storage authorization with ordinary operations, without changing their engine.
actor BatchRenameService: BatchRenaming {
    typealias Authorizer = @Sendable (FileOperation, URL) async throws -> Void
    private let authorize: Authorizer
    private var isExecuting = false

    init(authorize: @escaping Authorizer = { _, _ in }) { self.authorize = authorize }

    func preview(_ items: [FileItem], rules: BatchRenameRules) async throws -> BatchRenamePreview {
        try Task.checkCancellation()
        guard !items.isEmpty, items.count <= 10_000 else { throw BatchRenameFailure(String(localized: "Select 1–10,000 items in one folder.")) }
        let first = items[0].url.deletingLastPathComponent().standardizedFileURL
        guard items.allSatisfy({ $0.url.isFileURL && $0.url.deletingLastPathComponent().standardizedFileURL == first }),
              Set(items.map { $0.url.lastPathComponent }).count == items.count else {
            throw BatchRenameFailure(String(localized: "Select distinct items in the same folder."))
        }
        let root = first.resolvingSymlinksInPath()
        let fd = try openRoot(root); defer { close(fd) }
        let parent = try rootStamp(fd)
        let now = Date()
        // Deterministic Unicode ordering, independent of selection and current table sort.
        let sorted = items.sorted { $0.name.utf8.lexicographicallyPrecedes($1.name.utf8) }
        var rows: [BatchRenameRow] = []
        for (index, item) in sorted.enumerated() {
            try Task.checkCancellation()
            let original = item.url.lastPathComponent
            try checkCloud(root.appendingPathComponent(original))
            let value = try entry(fd, original)
            guard item.name == original, value.st_mode & S_IFMT == S_IFREG || value.st_mode & S_IFMT == S_IFDIR,
                  item.canReadContent, !item.metadataUnavailable else {
                throw BatchRenameFailure(String(localized: "“\(original)” is unavailable, online only, or not a regular file/folder. Download and refresh first; links and special items are excluded."))
            }
            // Dates come from the same checked entry, never stale browser metadata.
            let dates = (created: Date(timeIntervalSince1970: TimeInterval(value.st_birthtimespec.tv_sec)),
                         modified: Date(timeIntervalSince1970: TimeInterval(value.st_mtimespec.tv_sec)))
            var proposed = original, issue: String?
            do { proposed = try rules.name(for: item, index: index, now: now, dates: dates); issue = nameIssue(proposed) }
            catch { issue = error.localizedDescription }
            if proposed != original, issue == nil {
                if folded(proposed) == folded(original) { issue = String(localized: "Case/normalization-only changes use single-item Rename.") }
                else if try exists(fd, proposed) { issue = String(localized: "The target name already exists (including another selected item).") }
            }
            rows.append(BatchRenameRow(id: UUID(), original: original, proposed: proposed, stamp: stamp(value), issue: issue))
        }
        let duplicates = Dictionary(grouping: rows, by: { folded($0.proposed) }).filter { $0.value.count > 1 }
        let aliases = Dictionary(grouping: rows, by: { "\($0.stamp.device):\($0.stamp.inode)" }).filter { $0.value.count > 1 }
        for index in rows.indices where duplicates[folded(rows[index].proposed)] != nil {
            rows[index].issue = String(localized: "Two selected items propose the same name (case/Unicode insensitive).")
        }
        for index in rows.indices where aliases["\(rows[index].stamp.device):\(rows[index].stamp.inode)"] != nil {
            rows[index].issue = String(localized: "Selected hard-link aliases share an identity. Rename one alias per batch.")
        }
        try validateRoot(root, fd: fd, expected: parent)
        return BatchRenamePreview(root: root, parent: parent, rules: rules, recordedAt: now, rows: rows)
    }

    func apply(_ preview: BatchRenamePreview) async -> BatchRenameOutcome {
        guard !isExecuting, preview.canApply else { return BatchRenameOutcome(journal: nil, failure: String(localized: "Create a valid preview before Apply."), operations: []) }
        isExecuting = true; defer { isExecuting = false }
        let changes = preview.rows.filter(\.changes).map { Change(id: $0.id, from: $0.original, to: $0.proposed, expected: $0.stamp) }
        let result = await execute(changes, root: preview.root, parent: preview.parent)
        let remaining = result.states.filter(\.atDestination).map {
            BatchRenameApplied(id: $0.change.id, original: $0.change.from, renamed: $0.change.to, stamp: $0.current)
        }
        return BatchRenameOutcome(journal: remaining.isEmpty ? nil : BatchRenameJournal(root: preview.root, parent: preview.parent, entries: remaining), failure: result.failure, operations: result.operations)
    }

    func undo(_ journal: BatchRenameJournal) async -> BatchRenameOutcome {
        guard !isExecuting else { return BatchRenameOutcome(journal: journal, failure: String(localized: "A batch is already running."), operations: []) }
        isExecuting = true; defer { isExecuting = false }
        let changes = journal.entries.reversed().map { Change(id: $0.id, from: $0.renamed, to: $0.original, expected: $0.stamp) }
        let result = await execute(changes, root: journal.root, parent: journal.parent)
        let remaining = result.states.filter { !$0.atDestination }.map {
            BatchRenameApplied(id: $0.change.id, original: $0.change.to, renamed: $0.change.from, stamp: $0.current)
        }
        return BatchRenameOutcome(journal: remaining.isEmpty ? nil : BatchRenameJournal(root: journal.root, parent: journal.parent, entries: remaining), failure: result.failure, operations: result.operations)
    }

    private struct Change: Sendable { let id: UUID; let from: String; let to: String; let expected: FileEntryStamp? }
    private struct State: Sendable { let change: Change; var atDestination = false; var current: FileEntryStamp? }
    private struct Execution: Sendable { var states: [State]; var failure: String?; var operations: [FileOperation] = [] }

    private func execute(_ changes: [Change], root: URL, parent: FileEntryStamp) async -> Execution {
        var result = Execution(states: changes.map { State(change: $0, current: $0.expected) })
        do {
            try Task.checkCancellation()
            let fd = try openRoot(root); defer { close(fd) }
            // Preflight the entire batch before the first mutation.
            for change in changes {
                try await authorize(.rename(root.appendingPathComponent(change.from), name: change.to), root.appendingPathComponent(change.to))
                try validateRoot(root, fd: fd, expected: parent)
                try validate(change, root: root, fd: fd)
                try Task.checkCancellation()
            }
            for index in result.states.indices {
                try Task.checkCancellation()
                let change = result.states[index].change
                try await authorize(.rename(root.appendingPathComponent(change.from), name: change.to), root.appendingPathComponent(change.to))
                try Task.checkCancellation()
                try validateRoot(root, fd: fd, expected: parent)
                try validate(change, root: root, fd: fd)
                try rename(fd, from: change.from, to: change.to)
                result.states[index].atDestination = true
                result.operations.append(.rename(root.appendingPathComponent(change.from), name: change.to))
                result.states[index].current = nil
                let after = stamp(try entry(fd, change.to))
                guard let before = change.expected, sameContentIdentity(before, after) else {
                    throw BatchRenameFailure(String(localized: "“\(change.to)” changed during rename. Its current identity cannot be used for automatic recovery."))
                }
                result.states[index].current = after
            }
            try Task.checkCancellation()
        } catch {
            result.failure = error is CancellationError ? String(localized: "Cancelled.") : error.localizedDescription
            // Cancellation must not cancel recovery. Retain the lease until this task settles.
            let partial = result
            result = await Task.detached { [self] in await recover(partial, root: root, parent: parent) }.value
        }
        return result
    }

    private func recover(_ initial: Execution, root: URL, parent: FileEntryStamp) async -> Execution {
        var result = initial
        guard result.states.contains(where: \.atDestination) else { return result }
        do {
            let fd = try openRoot(root); defer { close(fd) }
            for index in result.states.indices.reversed() where result.states[index].atDestination {
                let state = result.states[index]
                do {
                    let change = Change(id: state.change.id, from: state.change.to, to: state.change.from, expected: state.current)
                    try await authorize(.rename(root.appendingPathComponent(change.from), name: change.to), root.appendingPathComponent(change.to))
                    try validateRoot(root, fd: fd, expected: parent)
                    try validate(change, root: root, fd: fd)
                    try rename(fd, from: change.from, to: change.to)
                    result.states[index].atDestination = false
                    result.states[index].current = nil
                    result.operations.append(.rename(root.appendingPathComponent(change.from), name: change.to))
                    let after = stamp(try entry(fd, change.to))
                    guard let before = change.expected, sameContentIdentity(before, after) else {
                        throw BatchRenameFailure(String(localized: "The restored entry changed externally."))
                    }
                    result.states[index].current = after
                } catch { result.failure = (result.failure ?? "") + String(localized: " Recovery of “\(state.change.to)” failed: ") + error.localizedDescription }
            }
        } catch { result.failure = (result.failure ?? "") + String(localized: " Recovery could not open the original folder: ") + error.localizedDescription }
        if !result.states.contains(where: \.atDestination) { result.failure = (result.failure ?? "") + String(localized: " Applied changes were rolled back.") }
        else { result.failure = (result.failure ?? "") + String(localized: " Some names remain changed. Review the remaining paths before closing.") }
        return result
    }

    private func validate(_ change: Change, root: URL, fd: Int32) throws {
        guard nameIssue(change.from) == nil, nameIssue(change.to) == nil, change.from != change.to else { throw BatchRenameFailure(String(localized: "Invalid rename plan.")) }
        try checkCloud(root.appendingPathComponent(change.from))
        guard let expected = change.expected, stamp(try entry(fd, change.from)) == expected else {
            throw BatchRenameFailure(String(localized: "“\(change.from)” changed since review. No unchecked entry will be renamed."))
        }
        guard try !exists(fd, change.to) else { throw BatchRenameFailure(String(localized: "“\(change.to)” already exists. No item will be overwritten.")) }
    }
    private func checkCloud(_ url: URL) throws {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: CloudFileState.keys)
        if let state = CloudFileState.read(values), state != .availableLocally && state != .downloadedNeedsUpdate {
            throw BatchRenameFailure(String(localized: "“\(url.lastPathComponent)” is not available locally. Download and refresh explicitly before renaming."))
        }
    }
    private func nameIssue(_ name: String) -> String? {
        guard !name.isEmpty, name != ".", name != "..", name.utf8.count <= 255,
              !name.contains("/"), !name.contains(":"), !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            return String(localized: "Use a nonempty name of at most 255 UTF-8 bytes without /, :, or control characters.")
        }
        return nil
    }
    private func folded(_ name: String) -> String { name.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).precomposedStringWithCanonicalMapping }
    private func openRoot(_ root: URL) throws -> Int32 {
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw posix(String(localized: "Open folder")) }
        return fd
    }
    private func rootStamp(_ fd: Int32) throws -> FileEntryStamp {
        var value = stat(); guard fstat(fd, &value) == 0 else { throw posix(String(localized: "Check folder")) }; return stamp(value)
    }
    private func validateRoot(_ root: URL, fd: Int32, expected: FileEntryStamp) throws {
        var path = stat(); let current = try rootStamp(fd)
        guard lstat(root.path, &path) == 0, path.st_mode & S_IFMT == S_IFDIR,
              current.device == expected.device, current.inode == expected.inode,
              path.st_dev == expected.device, path.st_ino == expected.inode else { throw BatchRenameFailure(String(localized: "The reviewed folder moved or was replaced. Create a new preview.")) }
    }
    private func entry(_ fd: Int32, _ name: String) throws -> stat {
        var value = stat(); guard fstatat(fd, name, &value, AT_SYMLINK_NOFOLLOW) == 0 else { throw posix(String(localized: "Check “\(name)”")) }; return value
    }
    private func exists(_ fd: Int32, _ name: String) throws -> Bool {
        var value = stat(); if fstatat(fd, name, &value, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        guard errno == ENOENT else { throw posix(String(localized: "Check target “\(name)”")) }; return false
    }
    private func rename(_ fd: Int32, from: String, to: String) throws {
        guard renameatx_np(fd, from, fd, to, UInt32(RENAME_EXCL)) == 0 else { throw posix(String(localized: "Rename “\(from)”")) }
    }
    private func posix(_ action: String) -> BatchRenameFailure { BatchRenameFailure(action + ": " + String(cString: strerror(errno))) }
    private func sameContentIdentity(_ a: FileEntryStamp, _ b: FileEntryStamp) -> Bool {
        a.device == b.device && a.inode == b.inode && a.size == b.size && a.modifiedSeconds == b.modifiedSeconds && a.modifiedNanoseconds == b.modifiedNanoseconds
    }
    private func stamp(_ value: stat) -> FileEntryStamp {
        FileEntryStamp(device: value.st_dev, inode: value.st_ino, size: value.st_size,
            modifiedSeconds: value.st_mtimespec.tv_sec, modifiedNanoseconds: value.st_mtimespec.tv_nsec,
            changedSeconds: value.st_ctimespec.tv_sec, changedNanoseconds: value.st_ctimespec.tv_nsec)
    }
}
