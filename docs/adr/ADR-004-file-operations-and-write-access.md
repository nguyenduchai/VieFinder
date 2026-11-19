# ADR-004: Explicit file operations and user-selected write access

- Status: Accepted for Phase 2
- Date: 2026-10-16
- Extends ADR-001/002; supersedes only ADR-003's read-only permission restriction.

## Context

Phase 2 adds Copy, Cut/Paste, Move, Rename, Duplicate, New Folder, Trash, conflicts, and drag/drop to the existing single browser. Operations must not block the UI or silently overwrite existing items. SwiftUI's lifecycle, Settings, local logging, sandbox, and Phase 1 navigation remain intact.

## Decision

Use a separate Sendable `FileOperationsProviding` interface and `FileOperationsService` actor. Keep `FileSystemProviding` read-only. Foundation performs file copies/moves and system Trash; public Darwin `lstat` checks directory entries without following symbolic links and `renamex_np` commits with exclusive-name or swap semantics. No third-party library, permanent-delete command, queue, pane, Workspace, or evidence subsystem is introduced.

The operation view model serially executes a user-initiated batch, suspends for conflict decisions, reports completed/skipped/cancelled/error results, and refreshes the current folder once. Navigation is locked during a batch; the main thread remains available to render, handle conflict choices, and use Settings. Normal Quit is refused during an active batch to avoid interrupting staged original data. This cannot protect against force quit, power loss, or storage removal.

Copy stages a new copy in a unique hidden directory on the destination volume. Move/Rename stages the source using Foundation's move API, which also handles volume boundaries. An exclusive rename refuses a name created by another process during preparation. An explicitly approved Replace verifies the destination's identity and metadata again, swaps the prepared item with it, and puts the previous destination in the system Trash. The staged payload retains the destination filename so previous versions remain recognizable in Trash. Recover replacements by dragging them out of Finder’s Trash; their original-location metadata refers to staging, so automatic Put Back is not supported. Folders are replaced as whole entries, never merged. If Trash fails, swap back and restore a moved source. Failed rollback retains the staging directory and reports its recovery path. Cleanup removes only owned staging copies or empty staging directories; it never intentionally removes a moved original or replaced original as temporary cleanup.

Conflict choices are Replace, Keep Both, Skip, Cancel, and Apply to All for this batch. Keep Both is the default button; Replace is never automatic. A changed entry requires a fresh decision. The stamp is an entry-level race check, not a filesystem snapshot or a recursive integrity guarantee against concurrent edits by other processes.

Upgrade only the user-selected entitlement to `com.apple.security.files.user-selected.read-write`. NSOpenPanel grants last for this session. Choosers attach as native sheets to the key/main application window, keeping permission decisions visibly owned by that window; app-modal presentation is only a fallback when no window exists. There are no persisted bookmarks, broad write exceptions, network permissions, or Full Disk Access requests. A destination outside a grant needs explicit native selection; OS permission failures remain visible. Drag/clipboard scopes that the app explicitly starts are balanced after the batch. OS grants, POSIX permissions, ACLs, TCC, and storage capabilities still determine success.

Embed one `NSTableView` through `NSViewRepresentable` for native multiple-row file URL dragging and the Edit responder chain. SwiftUI continues to own scenes, the sidebar, toolbar, state, and standard dialogs. Cut retains an in-process clipboard intent until Paste; external clipboard URLs default to Copy. Reading the clipboard occurs only on an explicit Paste. Moving consumes only successfully moved URLs from a cut owned by the current pasteboard change count. Text fields keep normal text Copy/Cut/Paste.

Drop planning reads filesystem device identities on the service actor. Same-volume drops default to Move; cross-volume, mixed, or unknown volumes default to Copy. Option requests Copy. The native drag cursor and footer preview identify the action/destination before acceptance. NSTableView caches data-source validation while the proposed row remains unchanged, so periodic native dragging updates recheck the prepared plan; prepare/perform callbacks accept that same validated plan without synchronous filesystem work. Folder targeting uses the actual pointer hit row. Dropping onto a regular folder targets it; dropping on the table background targets the current folder. The destination performs the move; the source never deletes a second time. Dragging out of the app advertises Copy only because destination-side permission and Move semantics are outside this phase's control.

## Consequences

No undo manager, transfer progress in bytes, pause/resume, durable operation journal, folder merge, or permanent deletion is promised. Foundation operations are synchronous on an actor; cancellation is observed at operation boundaries and commit checkpoints, not during Foundation's internal copy. Unsupported exclusive/swap filesystem operations fail safely rather than falling back to an overwriting rename. Recovery paths can remain after a failed rollback or abrupt process exit and must be inspected by the user; no future recovery subsystem is fabricated here.

Service tests use synthetic temporary data and an injected, isolated Trash handler for deterministic rollback coverage. Native UI and normal Release checks exercise the actual system Trash and sandbox grants separately. Test-time entitlement injection is not evidence of normal Release permission behavior.
