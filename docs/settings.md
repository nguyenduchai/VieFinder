# CaseFinder Settings

Open **CaseFinder → Settings…** (`⌘,`). The approved native “Theo nhóm” design groups related options in a sidebar. Changes save on this Mac immediately.

| Group | Behavior |
| --- | --- |
| Chung | Restore the previous window session; choose default layout and Inspector/File Shelf visibility for new Workspaces. |
| Hiển thị | Follow the system, Light or Dark appearance; choose default view and hidden-file visibility for new tabs. |
| Thao tác tệp | Opt into ordinary regular-file Copy/Duplicate hash verification; select SHA-256, SHA-512 or compatibility-only MD5. Existing Trash/conflict/queue/Evidence rules remain visible. |
| Lưu trữ | Choose a default storage policy for new Workspaces; review the existing per-Workspace policy and native folder-permission workflow. |
| Tìm kiếm & OCR | Choose the initial Central Search provider; inspect and explicitly clear a selected Workspace's private OCR index. |
| Phím tắt | Read existing keyboard commands. |
| Chẩn đoán | Debug, Info, Error or Off for local Apple Unified Logging. |

Existing Workspaces retain their saved layout, visibility and storage policy. Existing tabs retain their view and hidden-file setting. Older tabs without a hidden-file setting continue hiding those files. Changing defaults does not navigate a pane, enumerate a folder, run a hash/search/OCR job, start a transfer or change a saved permission.

When session restoration is off, the next launch creates one empty Workspace and retains all saved Workspaces, bookmarks and protected Evidence sources. Use the sidebar to reopen a saved Workspace. A corrupt/unsupported catalog still uses the existing load-error recovery, without silently overwriting it.

Ordinary copy verification is off by default. When enabled, newly submitted regular-file Copy/Duplicate tasks capture the chosen algorithm and compare source/destination data-fork hashes through the existing guarded pipeline. It can increase processing time. Folder/package/link copies retain normal behavior and do not receive a verified-tree claim. A committed copy remains on disk after verification failure/cancellation; inspect the reported path before explicit Retry, which can encounter an existing-file conflict. Move and Copy as Evidence retain their established semantics; Evidence verification always uses SHA-256. Hash matches describe observed bytes at that time, not future integrity or legal status.

The OCR index manager reads actual private Workspace summaries. Confirming Clear removes that Workspace's local recognized text and page mappings; original documents and other Workspaces are retained. Rebuild explicitly using OCR & Indexed Text. The confirmation and clear operation hold the shared admission gate so the target cannot be changed by another window or overwritten by simultaneous OCR work. Read/clear failures remain visible.

Settings does not change macOS system preferences, grant broad filesystem access, disable Evidence protection or add a synchronization service. Appearance follows semantic system colors. The transfer queue still permits up to two independent workers under the existing canonical path exclusions; there is no new concurrency preference.

See [ADR-020](adr/ADR-020-grouped-settings-and-captured-defaults.md), [architecture](architecture.md) and [PROGRESS](../PROGRESS.md) for ownership, validation evidence and limits.
