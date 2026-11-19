# ADR-007: Native windows, exclusive Workspace ownership and session restoration

- Status: Accepted for Phase 5
- Date: 2026-10-18
- Extends ADR-001–006. Supersedes their singleton Window restriction and window-local mutation gate. Retains SwiftUI App lifecycle, SwiftUI browser content and Settings.

## Context

Phase 5 requires New Window, opening a Workspace in a window, independent window state and restoration of simultaneous Workspaces. A per-window copy of the complete Phase 4 archive would lose updates from other windows. An operation or permission sheet must remain bound to its originating window, and closing a window must not discard an in-flight mutation. The specification permits, but does not require, opening the same Workspace in multiple windows.

## Decision

Keep the `@main` SwiftUI App and native Settings scene. Use a small public `NSWindowController`/`NSWindowDelegate` integration for browser windows hosting the existing SwiftUI MainWindow through `NSHostingController`. This provides explicit native close admission, key-window tracking, frame capture and deterministic session restoration without a second automatic scene restorer or a proxy replacing SwiftUI's internal window delegate. Keep native toolbars, title bars, Window menu, standard editing, semantic appearance and public APIs. No custom window chrome, tab/docking framework or third-party dependency is added.

`WorkspaceLibrary` owns the app-wide catalog, cached Workspace pane containers, grants/bookmarks, clipboard, mutation service, one FileOperationSession and one coalescing serial writer. Each window has its own WorkspaceViewModel, active Workspace, presentation/restoration state and dialogs. Windows reference distinct Workspace identities. A Workspace has at most one open window; choosing or opening an already-owned Workspace raises that window and leaves the caller unchanged. This explicit restriction prevents ambiguous ownership or last-writer-wins changes to the same Workspace. Rename is reflected in every sidebar/menu; Delete removes only the caller's active or an unopened Workspace, never another window's Workspace or documents.

File → New Window (`Command-N`) opens an unopened Workspace, or creates a uniquely named empty Local Only Workspace when all are already open. Workspace → Open Workspace in New Window and each sidebar Workspace's context menu open an unopened Workspace in another window or raise its existing owner. Switching an unopened Workspace in the current window retains the Phase 4 behavior. Show Main Window (`Command-0`) raises the most recently active browser window.

Commands follow the key browser window and its active pane. Browser commands are disabled when Settings has focus. Capture the originating model before scheduling asynchronous command work. A per-Workspace folder-access adapter shares grants but supplies the actual owner NSWindow to the native Open/Destination panel; subsequent focus changes cannot attach it to another window. Native sheets remain with their parent. One application-wide mutation batch runs at a time, with no queue. Pending file chooser/name/Trash dialogs also exclude competing mutation/chooser entry points; otherwise a chosen destination or submitted name could silently lose to a batch started in another window. Other windows may browse; completed operations refresh affected cached panes across windows and inactive Workspaces. Close and Quit protect pending interactions/restoration and the shared mutation session.

Archive version 2 adds stable window IDs, Workspace references, frame values, sidebar visibility and the last active window ID. Read and validate version 1 without changing its Workspace/bookmark state, then save version 2 through the existing serial atomic writer. Invalid/future files remain preserved. Validate unique window IDs, unique Workspace ownership, valid references and finite frame values. Save Workspace pane state and the complete window session in a single snapshot. Exclude partially restored containers from snapshot capture so another window’s edits cannot replace their pending saved paths with empty pane state; retain the complete record until restoration finishes. No per-window competing writer or UserDefaults copy exists. Restore all saved windows, then bring the last active one forward. Clamp frames to available screen work areas so a disconnected display cannot hide a title bar. Screen changes require no volume/source monitoring.

Closing an intermediate window removes that window from the next restored session and retains its Workspace. Closing the final browser window invokes normal Quit, preserving that final window and awaiting the writer, retaining Phase 0–4's last-close lifecycle. Normal Quit preserves all currently open windows. Save failures remain visible/retryable and require an explicit Quit Without Saving decision to exit. Force quit/power loss can still lose the latest pending edit.

## Consequences

Two Workspaces operate simultaneously with separate layouts, paths, histories, selections, divider proportions, active panes and window frames. Workspace pane state still persists when its window closes. Same-Workspace parallel views are intentionally unsupported in this phase; opening one raises the existing owner. Window tabbing is disabled to retain explicit independent windows. File selection, drafts, table scroll/column positions and error presentation remain session-only, as in Phase 4.

There are no new entitlements, storage sources, iCloud integration, volume monitors, Quick Look, Inspector, hashing, Evidence Mode, transfer queue, OCR or search. The filesystem safety engine and sandbox permission boundary remain unchanged. Tests and measured native Release evidence are recorded in PROGRESS.md.
