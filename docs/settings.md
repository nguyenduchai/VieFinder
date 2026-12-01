# Settings

Open **VieFinder → Settings…** (`⌘,`). Options are grouped in a sidebar with four sections. Changes are saved on this Mac immediately.

| Section | What it controls |
| --- | --- |
| **General** · Chung | Interface language (Same as macOS / English / Tiếng Việt, applied on next launch); restore the previous session; default layout (one, two side-by-side, two stacked or four panes) and Inspector / File Shelf visibility for new Workspaces. |
| **Appearance** · Giao diện | System, Light or Dark mode; default view (List, Icons, Columns) and hidden-file visibility for new panes; Quick Look / Inspector availability. |
| **File Operations** · Thao tác tệp | Optional SHA-256 verification after regular-file Copy/Duplicate; the rules in effect (Trash always confirms, conflicts reviewed per operation, up to two concurrent transfers); Activity Log retention (30/90/180/365 days), entry count and Clear; Evidence Source protection overview. |
| **Storage** · Lưu trữ | Default storage policy for new Workspaces (Local Only, iCloud Allowed, Unrestricted); how folder access, iCloud and external disks work; local-only processing. |

Defaults apply when a Workspace or pane is created. Saved Workspaces keep their own layout, visibility and storage policy, and changing a default never navigates a pane, scans a folder, runs a hash, starts a transfer or changes a saved permission.

When **Restore previous session** is off, the next launch creates one empty Workspace and keeps all saved Workspaces, bookmarks and Evidence Sources. Reopen a saved Workspace from the sidebar. A corrupt or unsupported catalog still uses the load-error recovery and is never silently overwritten.

Copy verification is off by default. When enabled, newly submitted regular-file Copy/Duplicate tasks reread the source and destination and compare SHA-256 hashes through the guarded pipeline, which can add processing time. Folders, packages and links keep the normal copy process. A committed copy stays on disk if verification fails or is cancelled; inspect the reported path before Retry. Copy as Evidence always runs its own SHA-256 verification. A matching hash describes the bytes observed at that time, not future integrity or legal status.

**Clear Activity Log…** removes every entry after confirmation; recorded operations can then no longer be undone from VieFinder. Files are not changed.

Settings does not change macOS system preferences, grant broad filesystem access, disable Evidence protection or add a sync service. Diagnostics use Apple's unified logging at a fixed Info level (`log stream --predicate 'subsystem == "com.local.casefinder"'`).

See [ADR-020](adr/ADR-020-grouped-settings-and-captured-defaults.md), [architecture](architecture.md) and [PROGRESS](PROGRESS.md) for ownership, validation evidence and limits.
