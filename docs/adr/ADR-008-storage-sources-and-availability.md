# ADR-008: User-authorized storage sources and truthful availability

- Status: Accepted for Phase 6
- Date: 2026-10-22
- Extends ADR-001–007. Retains sandbox rights, Workspace/window ownership and the existing mutation engine.

## Context

Phase 6 adds iCloud Drive, mounted local/external/network volumes, mount monitoring, unavailable-volume recovery and public iCloud metadata. Discovery does not grant sandbox permission. An external SSD may report non-removable media; a disk name cannot establish its hardware transport. iCloud synchronization belongs to macOS, and an app-specific ubiquity container is not the user's entire iCloud Drive.

## Decision

One MainActor observable `VolumeService` belongs to WorkspaceLibrary. A `MountedVolumeService` actor reads `FileManager.mountedVolumeURLs` and optional public URL volume properties away from the UI. Show each visible mounted volume by URL identity and reported name. Distinguish internal, external and mounted network storage only when public properties support it; do not invent USB/SSD transport or media details. Already-mounted network volumes are sources; the app does not discover or mount remote shares.

Observe public `NSWorkspace.didMountNotification`, `didUnmountNotification` and `didRenameVolumeNotification` at application scope. Balance observer tokens on release. Subscribe before the initial snapshot, reject superseded snapshots, update every window's sidebar, and expose Refresh Storage and snapshot errors. Volume enumeration is shallow; there is no recursive volume/file scan or raw-device subsystem.

An unmount immediately invalidates affected cached panes, including hidden panes and inactive Workspaces. Cancel pending listings and reject late completions. Remove stale rows/selection, retain the saved folder and history, and show a disconnected-volume explanation. Reject new work under known unavailable roots at component boundaries. The returning mounted snapshot permits explicit Retry; do not automatically restart file mutations, rewrite saved paths, or assume a different disk with the same mount point is the original disk. Normal filesystem/permission checks still apply on retry. Initial missing saved locations retain the prior error/recovery behavior.

A batch involving the removed source or destination cancels its pending service task and closes any pending conflict continuation. The existing mutation actor observes cancellation at its established safe checkpoints; Foundation's internal synchronous copy is not interruptible. Stop subsequent items, retain completed results and unconsumed Cut intent, release the shared gate, and explain reconnection/explicit retry. Keep existing staging/rollback/recovery-path safety. There is no durable queue, automatic replay, byte progress or generic transfer engine; those remain Phase 10.

The iCloud Drive sidebar and Go command use the native folder panel with an account-relative `Library/Mobile Documents/com~apple~CloudDocs` **location hint**, or an existing user-selected grant. This layout is a hint, not a public root-discovery contract; the person can select iCloud Drive in the system panel if it changes or is unavailable. Navigate to the actual panel result, never fabricate a container from the app's `url(forUbiquityContainerIdentifier:)`. Do not scan provider roots, enable iCloud accounts, add app-container/cloud entitlements or create a synchronization engine. Selected-folder grants and the existing app-scoped bookmarks remain the authorization boundary.

`CloudFileState` maps public ubiquitous-item resource values only. Show Cloud only, Downloading, Available locally, Local copy; update pending, Uploading or Sync issue only when supported. An item identified as ubiquitous but lacking detailed metadata shows iCloud status unavailable. Local/unknown items get no fabricated cloud status. An iCloud column is added to the native table only when such items are listed. Errors/conflicts have a text explanation, not only color.

`CloudFileService` reads fresh metadata and requests `startDownloadingUbiquitousItem(at:)` on an actor. Visible panes poll metadata for already-listed ubiquitous items every five seconds; polling reads no file content, performs no recursive query and preserves history/selection/drafts/navigation errors. Navigation and newer refreshes invalidate stale metadata completions. Download from iCloud is explicit in the File/context menu; opening a known cloud-only item requests its download and asks the user to open again once available. A successful request never claims completion. macOS retains ownership of synchronization, connectivity, account/quota errors and subsequent opening/copy/move behavior. Storage policy continues to check writes and grants no permission.

## Consequences

No entitlements, test-runner sandbox setting or archive schema change. Normal Release grants/signature and synthetic disk-image lifecycle are validated separately from Xcode test injection; the sandboxed UI runner cannot manage system disk devices. Bookmarks and pane paths continue through the Phase 4/5 single writer and restore model. No broad disk access, Full Disk Access, backend, telemetry, new dependency, system preference change or document-content indexing. Semantic native controls retain Light/Dark appearance. Quick Look, Inspector, hashing, Evidence Mode, OCR, search and the transfer queue remain outside this phase.

Injected tests prove status mapping, explicit requests/error handling, stale-result rejection, unavailable roots, batch cancellation and Cut retention. Native disk-image integration proves actual mount/unmount/reconnect events without touching a personal disk. Such a disk image is not physical USB surprise-removal or an iCloud-account synchronization test. Exact results and unperformed checks are recorded in PROGRESS.md.

Public references: [mounted volumes](https://developer.apple.com/documentation/foundation/filemanager/mountedvolumeurls(includingresourcevaluesforkeys:options:)), [NSWorkspace events](https://developer.apple.com/documentation/appkit/nsworkspace), [iCloud download states](https://developer.apple.com/documentation/foundation/urlubiquitousitemdownloadingstatus), [download requests](https://developer.apple.com/documentation/foundation/filemanager/startdownloadingubiquitousitem(at:)).

Phase 6 validation found that this host's ExFAT accepts Foundation copy but rejects `renamex_np(RENAME_EXCL)` with ENOTSUP. Preserve the existing safe failure instead of introducing an overwriting/racy fallback or expanding this phase into a new mutation engine. Native originals remain unchanged; explicit APFS Copy after remount and writes after app relaunch pass. ExFAT staged-write support remains a documented compatibility limit.
