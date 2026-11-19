# ADR-019 — Documents Workspace presentation, tabs and reference shelf

Date: 2026-11-07. Status: accepted by the user; implemented and validated (All-02, Release-03).

## Context

The user approved the “Hồ sơ & tài liệu” mockup as the default, retaining four-pane review and central search as supporting modes. This is an approved presentation/navigation extension after Phases 0–16, not a change to their operation semantics or a new MASTER_SPEC phase. Existing Workspace state and all previous tools must remain usable.

## Decision

New Workspaces use two side-by-side panes, Inspector and a File Shelf drawer. Existing decoded Workspaces retain their saved layout and visibility. The finite one/two/four-pane model and native split implementation remain. Zoom is transient and returns to the stored layout/dividers. The Workspace selector, file view selector, layout menu, central search and known-command palette use native SwiftUI controls and normal macOS commands.

Each stable pane owns one to sixteen independent tabs. A tab owns its browser, operation presentation, history, selection and view mode. Clipboard, queue, access, policy and Evidence services retain their existing scopes. Native view identity follows the active tab so delegates cannot keep a previous tab's model. Switching/closing tabs waits for pending interaction; global dialog admission also applies. Inactive restored tabs keep paths/history without listing until selected. Closing an active tab loads the tab selected next. Selection, drafts, scroll position and zoom are session-only.

Workspace archive version 4 adds bounded tab records/active IDs and Shelf visibility. The active tab mirrors the existing pane URL/history fields. Versions 1–3 remain readable; malformed tab IDs, modes, URLs, active mirrors or unsupported versions fail closed. Evidence remains required for versions 3 and 4. The existing atomic private writer persists the migration; adding tab state can advance modifiedAt. Before the first v4 write, the store retains exact legacy archive bytes in a mode-0600 `workspaces.pre-v4-<UUID>.json` alongside the private archive. An older application rejects v4, so reverting application versions requires the corresponding pre-migration Workspace backup. No automatic downgrade or removal of user fields is attempted.

List retains NSTableView. Icons use a virtualized NSCollectionView with native selection, keyboard editing commands, drag/drop and the same operation model. Gallery adds a selected-file QLPreviewView; Inspector uses the same public preview wrapper. Columns show the parent/current hierarchy, with shallow metadata-only parent access and a usable current folder when parent access fails. This is a bounded two-column browser, not an arbitrary-depth Miller hierarchy. Icons are generic system file/folder symbols; no folder-wide thumbnail worker is added. Preview is restricted to a selected regular file up to 64 MiB with confirmed local availability and does not request downloads or autoplay. Quick Look's existing panel/Space behavior remains.

File Shelf contains up to 1,000 metadata references per window/session. Collection/removal never copies, moves or deletes source files. An explicit review captures sources, destination, Workspace, pane and tab. Transfer starts only after the native review sheet dismisses and the captured owner/destination remains valid. A service decorator revalidates each collected source stamp and local availability before every attempt, including conflict resolution and Retry. The unchanged queue/operation engine still owns fresh policy/Evidence authorization, conflicts, staging, commits and recovery. Changed or missing references fail visibly; the user must explicitly collect again. The shelf is not a source snapshot and cannot prevent external writers from modifying files during operations.

Central search switches between the existing filename/metadata engine and explicitly indexed OCR text. Workspace roots include all tab folder references, deduplicated by the existing scanner. The two providers keep their query/results and disclose their scope. OCR indexing does not start from central search. Selection preview first revalidates a historical hit, then reads fresh single-entry metadata. OCR retains source page/frame and snippet information and existing read/reveal checks. Command-F keeps the existing advanced search sheet; Control-Command-F opens central search. The palette lists only known commands available at opening and rechecks normal admission after dismissal.

Shelf and Transfers share one bottom drawer. Enqueue brings Transfers forward. Their visibility is persisted independently; closing one exposes the other when enabled. Existing application menus, tools, Settings, sandbox entitlements and safety engines remain.

## Consequences and limits

- No third-party dependency, new network capability or entitlement.
- No Pause/Resume, reordering, generic Undo, Merge/Sync, duplicate cleanup, SFTP, natural-language parser, sidebar grouping or expansion beyond four panes.
- Shelf references, command/search results, transfer history and zoom are not persisted or replayed.
- Central OCR searches only the user's existing private OCR index; it is not a universal document-content search.
- Native previews are system-provider rendering, without claims of byte-identical rendering or support for every format.
- Regression tests explicitly select the prior one-pane presentation for old feature scenarios; separate tests cover new defaults, tabs, views, shelf, central search and four-pane zoom.

Validation results and remaining host limitations are recorded in PROGRESS.md, not inferred from this design decision.

Public API references: [Quick Look UI](https://developer.apple.com/documentation/quicklookui/), [NSCollectionViewDelegate](https://developer.apple.com/documentation/appkit/nscollectionviewdelegate).
