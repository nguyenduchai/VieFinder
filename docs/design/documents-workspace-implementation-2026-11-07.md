# Approved Documents Workspace — implementation and validation

Date: 2026-11-07. Status: complete; final full suite and universal Release PASS. PROGRESS.md retains the execution record.

The user approved “Hồ sơ & tài liệu” as the default, with four-pane review and central search as supporting modes. This work preserves the existing Phase 0–16 services and adds native presentation/navigation. MASTER_SPEC is unchanged; the feature list reviewed from FileOctopus is reference material, not an instruction to copy every advertised feature.

## Implemented behavior

| Area | Result and boundary |
| --- | --- |
| Default | New Workspaces use two side-by-side panes, Inspector and Shelf. Saved Workspaces retain their layouts. |
| Tabs | Up to 16 independent tabs per pane, with URL/history/view-mode persistence. `⌘T` creates; `⌃⌘W` closes a tab. Standard window Close remains unchanged. Inactive restored tabs load on selection. |
| Four-pane review | Existing native 1/2/4 layouts/dividers remain. `⌘⇧Return` zooms/restores the active pane without changing stored layout proportions. |
| Views | Existing native List; virtualized native Icons with generic system symbols; bounded parent/current Columns; selected-file Gallery. |
| Inspector | Selection follows the active pane/tab. Inline Quick Look requires a confirmed local regular file up to 64 MiB. Other entries retain metadata and explicit tool entry points. No autoplay or automatic cloud download. |
| Shelf | Up to 1,000 source references per window/session. Collection/removal keeps originals. Review captures the owner and destination; every transfer attempt revalidates the source and uses the existing queue, policy, Evidence and conflict/commit safety. |
| Search | `⌃⌘F` opens central filename/metadata or explicitly indexed OCR results. Page/frame/snippet and source validation are retained. `⌘F` keeps advanced filename Search. No implicit OCR/indexing or universal text extractor. |
| Commands | `⌃⌘P` filters known available commands; execution rechecks admission after sheet dismissal. Existing tool sheets remain. |
| Session | Archive v4 reads v1–v3, validates tab identity/active mirrors and requires Evidence fields. Before migration, exact old archive bytes are saved privately as `workspaces.pre-v4-<UUID>.json`. |

No third-party dependency, additional entitlement, Pause/Resume, queue reordering, generic Undo, Merge/Sync, duplicate cleanup, SFTP, natural-language parser, custom sidebar groups or expansion beyond four panes is included. Shelf references, zoom, selection, search results and executable work remain session-only. External writers remain outside an atomic source-snapshot guarantee.

## Source map

New application files:

- `Models/BrowserPresentation.swift`, `FileShelf.swift`, `WorkspaceCommand.swift`.
- `Services/FileShelfService.swift`, `ViewModels/FileShelfViewModel.swift`.
- `QuickLook/SelectedFilePreview.swift`.
- `Views/FilePane/FileIconView.swift`, `FileAlternateViews.swift`.
- `Views/MainWindow/CommandPaletteView.swift`, `FileShelfView.swift`.
- `Views/Search/WorkspaceSearchView.swift`.

New test files:

- `Tests/Unit/DocumentsWorkspaceTests.swift`.
- `Tests/UI/DocumentsWorkspaceUITests.swift`, `BrowserTestSupport.swift`.

Existing Workspace/pane/browser/operation presentation, window sizing/menus, Inspector/Search views, model metadata and Xcode registration were updated to integrate these additions. Legacy tests explicitly choose their old one-pane setup where their scenario needs it. Their test functions remain present. Unit assertions about newly created Workspaces and archive version were updated while retaining checks for prior fields and data preservation. OCR workflows additionally exercise the real persisted index through central search. No safety engine was replaced.

Architecture rationale: [ADR-019](../adr/ADR-019-documents-workspace-presentation.md). Usage: [README](../../README.md). Historical feature/reference review: [FileOctopus review](fileoctopus-review-2026-11-07.md).

## Validation record

The evidence directory is ignored `build/design-implementation-20261107-081825/`. Source/state backups, isolated products and private raw diagnostics are under `~/Library/Caches/CaseFinder-Design-20261107-081825/`.

- All-01: 307 unit functions passed; all 58 UI functions executed, with 42 passes and 16 failures. This is not the final acceptance run.
- Repairs fixed accessibility identifier inheritance, window placement near the Dock, Icons keyboard/mouse routing, native tab hit handling and a new Close Tab shortcut collision with macOS Close All. Search/Shelf test queries now use actual macOS accessibility roles and selectable-text values.
- Repair-03 passed Icons/Quick Look, reviewed Shelf Copy/Keep Both, and the real Vision/index/persist/reveal/clear workflow through central OCR in Light Mode.
- Repair-04 passed 309 unit functions, including regular-file preview bounds and exact private migration backup. Tab selection and restoration passed; the shortcut collision was identified at close and corrected afterward.
- Repair-05 passed all ten selected UI functions; Repair-07 passed the final Icons keyboard/context-menu workflow.
- **All-02: 309 unit functions / 321 executions in 43 suites and 58/58 native UI functions PASS.** Combined: 367 unique functions / 379 device executions, zero failed/skipped/expected failures. All 52 pre-existing UI functions remain and ran successfully.
- **Release-03: universal arm64 + x86_64 BUILD SUCCEEDED**, strict signature valid, original three entitlements; zero Swift compiler warnings/errors in final Debug/test and Release logs.
- **153 frozen code/project inputs match handoff.** Created 16 files, modified 44, removed zero. All prior ADRs, MASTER_SPEC and core mutation/safety/OCR/document engines retain their original bytes.
- Execution: ARM64 Mac, macOS 27.2 (26B123), Xcode 27.2 (27B52). Intel/macOS 14 runtime and public notarized distribution were not tested/claimed.

The application in `/Applications` and its previous rollback have not been replaced. Both signatures remain valid; the installed executable hash is unchanged. Original Workspace/preferences bytes and modes and OCR inventory match their pre-test snapshots after restoring only the native dialog settings used by tests.

The final result retains 24 runtime QoS warning summaries / 42 actual events, all with the known Foundation/AppKit Data Detectors wait. Exact Debug symbols include application bootstrap and one existing native table focus caller; no CaseFinder-owned worker/lock was identified in the wait. No suppression/workaround is applied. See the runtime analysis follow-up.

The verified package is ignored `build/design-implementation-20261107-081825/Products/CaseFinder-Documents-20261107.zip`. SHA-256: `fc4dcba8e9e642f633ee222195ef044aaa77454a4ce4df5eebe9dd37bc8b8bfe`. Re-extracted files/modes match Release-03 and pass strict signature verification. Delivering a ZIP avoids FinderInfo metadata added to a bare bundle in the synced Documents folder. The valid local-cache build remains available; the rejected bare packaging copy is excluded from delivery.

Native screenshots use synthetic fixtures: [default Light](../../build/design-implementation-20261107-081825/Screenshots/Documents-Default-Light.png), [Gallery Dark](../../build/design-implementation-20261107-081825/Screenshots/Documents-Gallery-Dark.png), [central Search](../../build/design-implementation-20261107-081825/Screenshots/Documents-Central-Search-Light.png). Full source file inventory and review patch are in the same ignored evidence directory.

Scope limits remain those in the behavior table and ADR-019. No later feature phase, installation, public release, commit or push was performed.
