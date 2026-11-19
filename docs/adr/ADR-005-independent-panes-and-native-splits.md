# ADR-005: Independent panes and native split layouts

- Status: Accepted for Phase 3
- Date: 2026-10-17
- Extends ADR-001/002/003/004; retains the single SwiftUI Window and Phase 2 operation service.

## Context

Phase 3 adds One Pane, Vertical Split, Horizontal Split, Quad Pane, independent navigation, mouse-resizable dividers, active-pane routing, and inter-pane file dragging. Four panes must browse independently without sharing selection, navigation requests, or history. Workspace storage and restoration belong to Phase 4.

## Decision

Use one MainActor observable `PaneContainerViewModel` per main window. It owns four stable `FilePaneViewModel` instances, a `PaneLayout`, and the active pane's identity. Each pane owns its own browser and operation view models, listing service actor, navigation revision/task, path draft, selection, history, loading/error state, and operation status. A layout displays the first one, two, or four panes. Hiding a pane retains its state in memory; if the active pane becomes hidden, Pane 1 becomes active. A fresh launch starts with One Pane and no folder selected.

Compose the existing browser with SwiftUI `HSplitView` and `VSplitView`. Vertical Split is side by side; Horizontal Split is top/bottom; Quad uses two horizontal pairs in a vertical split. The container and each pane receive finite sizes from their available geometry, so native table/empty/error fitting sizes cannot expand the split hierarchy or cause a constraint feedback loop. Dividers use native mouse resizing and minimum pane sizes. Two-column layouts require a window at least 1000 points wide to keep their native hosting/table controls within the visible detail column. Quad rows can resize their vertical dividers independently. Divider positions are managed by the mounted native split views, with no custom persistence or restoration across layout changes/relaunch. Saving sizes, layouts, or paths in a Workspace is explicitly deferred to Phase 4.

The native View menu exposes the four layouts with the specification's shortcuts (Command-1, Command-2, Command-Shift-2, Command-4). Control-Tab and Control-Shift-Tab cycle visible panes. Multi-pane headers provide a named activation button and local navigation controls. Active state has both an accent outline and an Active text label. Path-field focus, table mouse/keyboard focus, context clicks, and accepted drops activate their owning pane. Header/keyboard activation explicitly requests the native table responder (or the empty pane's path field). Global File/Go commands, Favorites, toolbar navigation, and the window title follow the active pane. Text editing retains the normal native responder behavior.

Share the session folder-access service and clipboard service across panes so explicit folder grants and owned Cut intent work throughout the window. Keep the existing filesystem mutation actor unchanged. A small MainActor `FileOperationSession` admits one mutation batch at a time; it has no queue. Other panes can still navigate/select. The originating pane keeps its navigation lock. Folder chooser entry points are disabled across the window during a batch so a second native sheet cannot compete with a later conflict; paths/history/folder opening in other panes remain available. A conflict activates its originating pane before presentation. Layout changes are disabled while a batch, chooser, or confirmation/name sheet is pending; sheets retain their originating pane. The termination delegate checks the entire session, including operations started in Pane 2–4.

After a batch, refresh the owner as in Phase 2 and refresh other panes that display a changed directory, including hidden panes and panes inside moved/renamed/trashed or potentially replaced destination roots. Match normalized paths so directory-URL trailing slashes do not hide invalidations. A sibling refresh intersects selection with remaining entries and preserves history, path drafts, and existing errors. If another pane is already navigating, defer one refresh until its current request finishes; navigation revisions still reject stale results. This is operation-triggered synchronization, not a filesystem watcher.

Reuse native file-URL drag/drop from Phase 2. The destination pane activates and performs the validated Copy/Move; the shared session excludes overlapping mutations. Same-volume defaults to Move, cross-volume/mixed/unknown to Copy, Option to Copy. Existing preview, native permissions, conflict sheets, and source-never-deletes-twice semantics remain in force. Successful operations refresh both visible ends. No custom drag transport or transfer queue is added.

## Consequences

Only visible panes create native table views, but all four pane models remain alive for this session. Layout switching may recreate a table and reset its scroll/column position; folder/history/selection/error state remains. Native minimum sizes constrain divider motion. External filesystem changes still require Refresh unless caused by an operation in this window. A moved open folder stays at its original path and reports an unavailable-folder error; there is no implicit path remapping or storage reconnection.

Unit tests cover independent state and pending navigation, hidden-pane retention/invalidation, Cut/Paste across panes, sibling selection/error preservation, and the shared mutation gate. Native UI tests cover four independent browsers, menu/keyboard focus routing, layout geometry, actual mouse divider resizing, and inter-pane mouse Move/Option Copy/conflicts. Existing Phase 0–2 tests remain regression gates.

No Workspace model, persistence, restore layout/path, storage policy, multi-window behavior, iCloud, watcher, inspector, Quick Look, hashing, Evidence Mode, transfer queue, search, or OCR is introduced.
