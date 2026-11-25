import Foundation

/// One item of an Undo, checked before anything is changed.
struct ActivityUndoStep: Identifiable, Sendable {
    enum Action: Sendable { case restoreName, moveBack, putBack, moveToTrash }
    let id = UUID()
    let item: ActivityItem
    let action: Action
    /// Where the item is now.
    let current: URL
    /// Where Undo puts it; nil when it goes to the Trash.
    let target: URL?
    /// Why this item is left as it is, or nil when Undo may proceed.
    var blocked: String?

    /// Operations that reverse this item, in order. They go through the same
    /// Evidence and storage-policy checks as any other file operation.
    var operations: [FileOperation] {
        switch action {
        case .moveToTrash: return [.trash(current)]
        case .restoreName:
            guard let target else { return [] }
            return [.rename(current, name: target.lastPathComponent)]
        case .moveBack, .putBack:
            guard let target else { return [] }
            let folder = target.deletingLastPathComponent()
            var operations: [FileOperation] = [.move(current, to: folder)]
            if current.lastPathComponent != target.lastPathComponent {
                operations.append(.rename(folder.appendingPathComponent(current.lastPathComponent), name: target.lastPathComponent))
            }
            return operations
        }
    }
}

struct ActivityUndoPlan: Identifiable, Sendable {
    let id = UUID()
    let entry: ActivityEntry
    var steps: [ActivityUndoStep]
    var runnable: [ActivityUndoStep] { steps.filter { $0.blocked == nil } }
    var blockedSteps: [ActivityUndoStep] { steps.filter { $0.blocked != nil } }
    var isRedo: Bool { entry.role == .undo }
}

/// Builds and re-checks Undo plans. Never changes the filesystem.
enum ActivityUndoPlanner {
    /// - Parameter isProtected: true for locations inside an Evidence Source.
    nonisolated static func plan(_ entry: ActivityEntry, isProtected: @Sendable (URL) -> Bool) -> ActivityUndoPlan {
        // Reverse order: later changes are undone first.
        ActivityUndoPlan(entry: entry, steps: entry.items.reversed().map { check(step(for: $0), isProtected: isProtected) })
    }

    nonisolated static func step(for item: ActivityItem) -> ActivityUndoStep {
        switch item.change {
        case .created:
            return ActivityUndoStep(item: item, action: .moveToTrash, current: item.result, target: nil)
        case .trashed:
            return ActivityUndoStep(item: item, action: .putBack, current: item.result, target: item.original)
        case .relocated:
            let sameFolder = item.original?.deletingLastPathComponent().standardizedFileURL == item.result.deletingLastPathComponent().standardizedFileURL
            return ActivityUndoStep(item: item, action: sameFolder ? .restoreName : .moveBack, current: item.result, target: item.original)
        }
    }

    /// Checks that the item is still the one VieFinder changed and that its
    /// original place is free. Called when planning and again right before Undo.
    nonisolated static func check(_ step: ActivityUndoStep, isProtected: @Sendable (URL) -> Bool) -> ActivityUndoStep {
        var step = step
        step.blocked = reason(step, isProtected: isProtected)
        return step
    }

    private nonisolated static func reason(_ step: ActivityUndoStep, isProtected: @Sendable (URL) -> Bool) -> String? {
        if isProtected(step.current) || step.target.map(isProtected) == true {
            return String(localized: "Inside an Evidence Source. VieFinder never writes there.")
        }
        guard let expected = step.item.stamp else { return String(localized: "Its identity was not recorded.") }
        switch ActivityStamp.lookup(step.current) {
        case .missing:
            return step.action == .putBack
                ? String(localized: "No longer in the Trash.")
                : String(localized: "No longer at \(step.current.deletingLastPathComponent().path).")
        case .unreadable:
            return step.action == .putBack
                ? String(localized: "VieFinder cannot reach this item in the Trash. Use Put Back in Finder.")
                : String(localized: "VieFinder no longer has access to this folder. Open it again, then retry.")
        case let .found(stamp):
            guard stamp.matches(expected) else {
                return String(localized: "Changed after the operation (size, date or identity differ). Left as it is.")
            }
            if step.action == .moveToTrash, stamp.isDirectory {
                let contents = (try? FileManager.default.contentsOfDirectory(atPath: step.current.path)) ?? []
                if contents.contains(where: { $0 != ".DS_Store" }), step.item.original == nil {
                    return String(localized: "The folder is no longer empty. Left as it is.")
                }
            }
        }
        guard let target = step.target else { return nil }
        let folder = target.deletingLastPathComponent()
        guard case let .found(parent) = ActivityStamp.lookup(folder), parent.isDirectory else {
            return String(localized: "The original folder \(folder.path) no longer exists.")
        }
        switch ActivityStamp.lookup(target) {
        case .missing: return nil
        case let .found(occupant):
            // A case-only rename refers to the same entry on case-insensitive volumes.
            if occupant.device == expected.device && occupant.inode == expected.inode { return nil }
            return String(localized: "“\(target.lastPathComponent)” is already taken in \(folder.lastPathComponent).")
        case .unreadable:
            return String(localized: "VieFinder no longer has access to \(folder.path).")
        }
    }

    /// The journal item describing what an Undo step did, so the Undo can be redone.
    nonisolated static func reversal(_ step: ActivityUndoStep, finalURL: URL) -> ActivityItem {
        switch step.action {
        case .moveToTrash:
            return ActivityItem(change: .trashed, original: step.current, result: finalURL, stamp: ActivityStamp.read(finalURL))
        case .putBack:
            // Redo moves it to the Trash again rather than into the Trash folder by path.
            return ActivityItem(change: .created, original: step.current, result: finalURL, stamp: ActivityStamp.read(finalURL))
        case .restoreName, .moveBack:
            return ActivityItem(change: .relocated, original: step.current, result: finalURL, stamp: ActivityStamp.read(finalURL))
        }
    }
}
