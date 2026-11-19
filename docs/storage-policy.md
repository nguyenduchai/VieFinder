# Workspace storage policy

Every new Workspace starts with **Local Only**. Change the active Workspace's policy explicitly under **Workspace → Storage Policy**.

| Policy | Local / external disk | Recognized iCloud | Other recognized cloud |
| --- | --- | --- | --- |
| Local Only | Allowed | Blocked | Blocked |
| iCloud Allowed | Allowed | Allowed | Blocked |
| Unrestricted | Allowed | Allowed | Allowed |

macOS permissions still apply in every case. A policy grants no folder access. Reading/browsing is allowed by policy; native folder grants and OS permissions determine access.

Before each write, the service checks the destination, including Paste, Copy/Move To, drag/drop, New Folder, Rename and Duplicate. A conflict retry is checked again. A blocked write leaves that item untouched and shows the policy with instructions to choose a local destination or change the Workspace policy. Completed earlier items in a batch remain completed. Trash keeps its existing explicit confirmation and is not treated as a cloud destination write. This is not Evidence Mode or a source write blocker.

Recognition uses Apple's public ubiquitous-item metadata and recognized roots relative to the account home: `Library/Mobile Documents`, `Library/CloudStorage`, `Dropbox`, `Google Drive`, and `OneDrive`. Component comparisons prevent a similarly named local sibling from being blocked. Existing symlink ancestors are resolved before classification, including when the final destination name is new.

This guard cannot identify every custom synchronization folder, legacy/provider-specific location, network service or external filesystem race. **Local Only means a guard against recognized cloud destinations, not proof that an arbitrary local path is never synced.** Phase 4 introduced no provider integration. Phase 6 adds mounted-volume monitoring, a user-authorized iCloud Drive source, public ubiquitous-state display and explicit download requests (ADR-008). These do not weaken destination policy or grant permissions. No provider scan, app cloud entitlement or custom synchronization engine is introduced.

Workspace state and scoped bookmarks stay in the app's sandboxed Application Support directory in `workspaces.json`; documents are never copied into that file. Deleting a Workspace removes saved state, not files on disk. See [ADR-006](adr/ADR-006-workspaces-persistence-and-storage-policy.md) for ownership, persistence and permission decisions.
