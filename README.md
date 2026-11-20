# VieFinder

Native macOS file browser, implemented in Swift and SwiftUI. The product was renamed from CaseFinder to **VieFinder** on 2026-11-19; earlier records in `PROGRESS.md`, `MASTER_SPEC.md` and `docs/` keep the old name. The bundle identifier stays `com.local.casefinder` so existing Workspaces, folder grants, Evidence Sources, OCR indexes and settings in the app's sandbox container keep working. The app icon is an Icon Composer document (`VieFinder/AppIcon.icon`): Xcode builds the Liquid Glass icon for macOS 26+ and a standard `.icns` fallback for earlier systems. **Phases 0–16 are complete, including Advanced Document Tools.** See [PROGRESS.md](PROGRESS.md) for verified status and [MASTER_SPEC.md](MASTER_SPEC.md) for the full roadmap.

## Languages

VieFinder ships in **English** and **Vietnamese**. Source strings are English; every interface string, menu, dialog and error message has a Vietnamese translation in `VieFinder/Localizable.xcstrings`. The app follows the macOS language (System Settings › General › Language & Region, including the per-app language list). **Settings › General › Interface language** can override it for VieFinder only (Same as macOS / English / Tiếng Việt); the choice applies the next time VieFinder opens. System-provided text such as file kinds and standard menu items follows the same language. Exported verification reports (TXT/CSV), log messages and on-disk names such as the Keep Both “ copy” suffix stay in English so records remain stable. The default Workspace created before localization keeps its stored name and is shown as “Workspace” / “Hồ sơ”. Tests run with the scheme language set to English.

## Requirements

- macOS 14.0 or later.
- Xcode with the macOS SDK and a Swift 6 compiler. The current validation environment is recorded in `PROGRESS.md`.
- No third-party dependencies, package installation, network services, or developer-specific paths.

## Open and run

Open `VieFinder.xcodeproj`, select the shared **VieFinder** scheme and **My Mac**, then Run. Automatic signing is configured; choose your own development team if Xcode requests one. For a local command-line build, ad-hoc signing requires no team:

```sh
xcodebuild -project VieFinder.xcodeproj -scheme VieFinder \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData" CODE_SIGN_IDENTITY=- build

open "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData/Build/Products/Debug/VieFinder.app"
```

The app restores its browser windows, or opens one empty window on a fresh store. Standard macOS commands provide About, Settings (`⌘,`), Hide, Quit, Edit, and Window behavior. **File → Show Main Window** (`⌘0`) raises the most recently active browser window. Closing the final browser window invokes normal Quit and saves that window for the next launch.

## Browse files

- Choose **File → Open Folder…** (`⌘⇧O`), the **Open Folder…** button in an empty pane, or **Open Folder…** from the folder menu at the start of a pane's path field, then select a directory in the native chooser.
- Desktop, Documents, and Downloads appear under Favorites. The first visit to a location outside an existing grant opens the system chooser at that location. The app always uses the folder actually chosen.
- The native list shows Name, Size, Kind, and Date Modified, with folders first and natural filename ordering. Hidden entries are omitted. The listing is shallow; it does not recursively inspect folders or read file contents.
- Double-click a folder to navigate. Double-click a file, package, or symbolic link to open it with its default macOS application. **File → Open** (`⌘O`) opens the selected item.
- Each pane shows its location as a breadcrumb of the last three folders; click a folder name to go there. Click the free space in the breadcrumb (or the current folder's name) to type an absolute path, `~/path`, or `file://` URL and press Return; Escape cancels. **Go → Go to Folder…** (`⌘⇧G`) opens the same entry with suggestions from folders this window has visited, Favorites and mounted volumes (accent-insensitive, ↑↓ to choose, Tab to complete); a path outside existing grants still goes through the macOS folder chooser. Use Back (`⌘[`), Forward (`⌘]`), Enclosing Folder (`⌘↑`), or **Go → Refresh** (`⌘R`) to navigate. The pane's folder menu also lists the enclosing folders.
- **View → Filter Current Folder** (`⌥⌘F`) or the filter button in the breadcrumb narrows the listed items by name as you type (case- and accent-insensitive). It never searches subfolders, hides selected items that no longer match, shows "N of M items", and clears when the pane navigates elsewhere. Escape or ✕ closes it.
- Empty, loading, and error states are visible. Failed navigation preserves the last successful folder and history. If access is denied, use Choose Folder to grant that location through the system chooser.

User-selected read/write access is retained using local app-scoped security bookmarks. Relaunch restores saved folder grants and pane paths; missing/revoked grants show a recovery message and can be granted again through the native chooser. macOS may still deny a protected location. There is no Full Disk Access request. Opening a file in another editor gives that application its normal behavior; this app does not make an external editor read-only.

## Manage files

Select files in the list, then use the context menu or File menu:

- **Copy To… / Move To…** chooses the destination using the native folder panel.
- **Edit → Copy / Cut / Paste** (`⌘C`, `⌘X`, `⌘V`) works when the file table has focus. Cut changes no files until Paste. In the path/name fields these commands edit text normally.
- **Rename…**, **Duplicate** (`⌘D`), **New Folder…** (`⌘⇧N`), and **Move to Trash…** operate on the selection/current folder. Trash asks for confirmation; recover items using Finder's Trash.
- Conflicts offer **Replace, Keep Both, Skip, Cancel**, with **Apply to all** for this batch. Keep Both is the default. Replace retains the old destination in Trash and replaces folders in full; it does not merge their contents. Recover replaced items by dragging them out of Finder’s Trash; automatic Put Back is not supported for staged replacements.
- Drag one or more files onto a folder row or the table background. The footer and native drag cursor preview the action. Same-volume drops default to Move; cross-volume drops default to Copy. Hold Option for Copy. Dragging out advertises Copy. Grant the source/destination folders if macOS denies access.

Operations execute off the UI thread. Copy/Move/Duplicate/Paste/drop use the shared Transfer Queue with up to two independent workers and lock their originating pane; other panes can browse and enqueue transfers. Completed/skipped counts and errors appear in the originating pane. Normal Quit is refused until the operation/conflict finishes. The bottom Transfer Queue shows actual copy data bytes, speed, Cancel Transfer, Retry and Clear Completed. Pause/resume, permanent deletion and general Undo are unavailable. If rollback fails, the error gives a retained staging location for manual recovery. Force quit/power loss and concurrent external filesystem changes cannot be made transactional by this foundation.

**File → Batch Rename…** adds explicit preview, prefix/suffix, literal find/replace, original filename, date and counter rules for selected siblings. No name changes before Apply. Targets must be free; errors/cancellation attempt checked reverse renames, with remaining paths shown if recovery fails. **Undo Batch** is available within the open sheet only and requires unchanged entries/free original names. See [Batch Rename](docs/batch-rename.md) for composition, counter order and limits.

## Documents Workspace

On macOS 26 and later the window uses the system's Liquid Glass materials for its navigation layer: the native toolbar, each pane's navigation capsules (pane badge with Back/Forward, folder menu with path field, New Pane Tab) and the floating Shelf/Transfers bar. File lists, previews and the Evidence band stay opaque. The sidebar and Inspector use the system's standard split-view columns, so they follow whatever appearance the installed macOS gives them. The window subtitle shows the Workspace name and storage policy. On macOS 14–15 the same layout keeps the earlier opaque styling and a docked drawer.

New Workspaces open with two panes side by side, Inspector on the right and File Shelf below. Previously saved Workspaces retain their layout. The native toolbar selects the Workspace, file view and layout. **View → New Pane Tab** (`⌘T`) creates an independent tab; **Close Pane Tab** (`⌃⌘W`) keeps at least one. Each pane supports up to sixteen tabs; paths, histories and view modes restore, while selection remains session-only. **Zoom Active Pane / Restore Pane Layout** (`⌘⇧Return`) temporarily enlarges one pane without losing the four-pane layout or dividers.

**View → File View** selects List, Icons, Columns or Gallery. List retains the existing native table; Icons use system file/folder symbols. Columns show the parent/current hierarchy and keep the current folder usable when its parent cannot be read. Gallery and Inspector render the selected locally available regular file up to 64 MiB through macOS Quick Look. No folder-wide thumbnail scan, automatic download or autoplay is added. Space keeps the normal Quick Look panel.

**File Shelf** collects references to selected files from multiple folders, up to 1,000 per window/session. Collection and Remove References keep original files. Choose a destination pane, then **Copy/Move to Active Pane…**, inspect the captured sources/destination and confirm. The existing transfer engine handles conflicts, policy, Evidence, staging and Retry. Each collected source is checked again on every attempt; changed or missing files must be collected again. Move from Evidence and writes into Evidence remain blocked. Shelf references are not saved across launch. Shelf and Transfers share the lower drawer; enqueue brings Transfers forward. While its panel has nothing to show, the drawer collapses to a one-line strip with **Add Selection**, a short status, **Details** and **Hide**; it expands again when the Shelf receives files or a transfer starts, and **Details / Collapse** toggles it manually for the session.

**Workspace Search** (`⌃⌘F`, toolbar magnifier) opens central filename/metadata and indexed-text/OCR results. Filename Workspace scope includes every pane tab folder. OCR searches only explicitly indexed documents in the current Workspace; it never starts indexing automatically. Page/frame and snippets link back through the existing validation. **Advanced Filename Search** (`⌘F`) and all existing tools remain available. **Tools → Commands…** (`⌃⌘P`) is Quick Open: type part of a name to jump to a Workspace, a recently visited folder, an open pane tab or a Favorite, with the active pane's available commands listed below. Start with `>` to list only commands.

Workspace archive v4 reads earlier v1–v3 sessions. Before the first v4 write, the store retains exact legacy archive bytes in a mode-0600 `workspaces.pre-v4-<UUID>.json` alongside the private archive. Older applications reject v4; restore the corresponding pre-migration Workspace backup when rolling back an application version. The implementation adds no Pause/Resume, Merge/Sync, generic Undo, remote client or natural-language parser. See [ADR-019](docs/adr/ADR-019-documents-workspace-presentation.md) for scope and limits.

## Multiple panes

- **View → One Pane** (`⌘1`), **Vertical Split** (`⌘2`, side by side), **Horizontal Split** (`⌘⇧2`, top/bottom), or **Quad Pane** (`⌘4`) chooses the layout. Drag the native dividers to resize. Quad's two rows have independent vertical dividers. Two-column layouts require a window at least 1000 points wide so both panes' controls remain visible.
- Each pane keeps its own folder, path draft, history, selection, loading/error state, and operation status. Switching layouts retains all four pane models in memory, including hidden panes.
- Click a pane's path/list or its numbered badge to activate it. With two or more panes, the active pane has an accent line along its top edge and a filled number badge. `⌃Tab` / `⌃⇧Tab` cycles visible panes. Global File/Go commands and Favorites follow that pane. Each pane has a single navigation row: badge, Back, Forward, folder menu, path field and New Pane Tab; the window toolbar holds only Workspace-wide controls.
- Drag selected files onto another pane's table background or folder row. The destination previews and performs the same Phase 2 Copy/Move rules and conflict handling. Both affected listings refresh. Cut in one pane and Paste in another uses the shared clipboard intent.
- A sibling refresh keeps surviving selections and history. A pane viewing a folder moved/renamed/trashed elsewhere shows an error at its original path. External changes still need Refresh.

Layout changes are unavailable while an operation or native chooser/dialog is pending. Folder choosers wait until a batch finishes, preventing competing sheets; paths/history and folder double-click navigation in other panes remain available. If a layout hides the active pane, Pane 1 becomes active. Each Workspace saves its layout, paths, history, active pane and divider proportions. Table scroll/column positions and selection are not persisted across launch.

## Workspaces

Use **Workspace → New Workspace…** (`⌘⌥N`) or the sidebar button, enter a unique name, and Save. The sidebar and Workspace menu switch the active Workspace within the existing window. Each Workspace has four independent panes, including hidden panes. Rename/Delete act on the active Workspace; Delete asks for confirmation and keeps all documents on disk. Deleting the last Workspace creates an empty Local Only Workspace.

Workspace state is saved locally and atomically in the app’s sandboxed Application Support directory as `workspaces.json`. Quit waits for the latest save; reopening restores the last active Workspace, paths, Back/Forward history, layout, active pane and divider proportions. Missing folders retain their saved paths and offer Choose Folder. Save errors expose Retry Save. Invalid/unsupported files are preserved with Retry Load; the app never silently resets them. Abrupt termination can lose the most recent pending state change.

Every new Workspace uses **Local Only**. **Workspace → Storage Policy** offers Local Only, iCloud Allowed and Unrestricted. Policy is checked before writes, including Paste and drag/drop. Local Only blocks recognized cloud destinations; iCloud Allowed permits recognized iCloud but blocks other recognized cloud roots. A blocked write explains how to choose a local destination or explicitly change policy. No policy grants OS permissions. Recognition cannot cover every custom synchronization folder; see [storage policy and limits](docs/storage-policy.md). The Phase 6 storage sources preserve these policy checks; see below.

Workspace switching/policy changes wait for pending file operations, navigation and dialogs.

## Multiple windows

- **File → New Window** (`⌘N`) opens an unopened Workspace. If every Workspace already has a window, it creates a uniquely named empty Local Only Workspace.
- **Workspace → Open Workspace in New Window** opens a chosen Workspace in another window. A Workspace's sidebar context menu also offers **Open in New Window**.
- Each Workspace can have one open window. Choosing a Workspace already open elsewhere raises its existing window and keeps the caller's state. Unopened Workspaces can still be selected within the current window.
- Each window keeps its own layout, pane paths/histories/selections, active pane, divider proportions, position, size and sidebar visibility. Native File/Go/View/Workspace commands follow the key browser window. Browser commands are disabled while Settings has focus; text fields retain native editing commands.
- **View → Show Sidebar** (`⌃⌘S`) and the native sidebar toolbar button affect only the current window; visibility is restored with its session.
- Use the standard **Window** menu to bring a window forward, minimize or zoom it. Closing one of several browser windows keeps the others running and retains its Workspace; that explicitly closed window is omitted from session restoration.
- Normal Quit waits for one shared writer and preserves every open window. Relaunch restores their Workspace state and frames, then raises the last active window. Frames are fitted to available screen work areas if displays have changed. Closing the last browser window uses the same awaited Quit behavior.

One app-wide queue schedules transfers; legacy destructive commands, Copy as Evidence and report export retain exclusive mutation admission. A pending file chooser/name/Trash dialog also prevents competing mutation/chooser entry points until resolved. Other windows may browse; operation completion refreshes affected cached panes in other windows and inactive Workspaces. Cut/Paste shares the same owned clipboard intent. Folder/destination panels and conflict/name/Trash dialogs stay with their originating window. Finish pending loading/operations/dialogs before closing their window or quitting. New Window is unavailable during pending interactions. Save/load errors retain the Phase 4 recovery behavior, including restoration of all saved windows after Retry Load. No additional filesystem entitlement is required.

## iCloud Drive and mounted volumes

The sidebar has collapsible **Workspaces** (＋ creates one), **Favorites**, **Evidence Sources** (every protected source, with a lock), **Locations** and **Saved Searches** sections, and a storage-policy chip at the bottom that changes the active Workspace's policy. **Locations** lists iCloud Drive and volumes already mounted by macOS, each with a thin capacity bar and free space from system metadata (contents are never scanned); removable volumes show an Eject button. Volume names and classifications come from system metadata. USB drives, SSDs, hard disks and cards appear when mounted; the app does not guess hardware transport from a name. Mount/unmount/rename events update every window. The refresh button on the Locations header retries discovery. Choosing a source uses the same native permission panel and saved bookmarks as other folders.

**iCloud Drive** is available from Storage and Go. It opens the system folder panel at an account-relative location hint unless that location already has a grant. If the hint is unavailable, choose iCloud Drive in the panel; account and service availability belong to macOS. Cancelling keeps the current folder. The app has no custom sync engine or app iCloud container entitlement.

For items that macOS identifies as ubiquitous, the native table adds an **iCloud** column. Public metadata may report Cloud only, Downloading, Available locally, Local copy; update pending, Uploading or Sync issue. Missing metadata stays unavailable. Visible panes refresh already-listed cloud metadata every five seconds; no document-content reads, recursive scans, provider indexing or made-up percentage occur. The status cell's help text exposes a reported error/conflict reason.

Select a cloud item and use **File → Download from iCloud**, or its context menu. Opening a known cloud-only item also requests download. A request reports only that macOS accepted the request; open again after it is available locally. The system manages download/upload, connectivity and account/quota failures. Copy/Move still use explicit commands and the Workspace's existing storage policy.

If a volume disappears, affected panes clear stale rows and selection, keep their saved paths/history, and show **Volume disconnected**. Other folders/windows remain usable. Reconnect the disk, refresh Storage if needed, then click **Retry**. A remounted path is not an identity guarantee; inspect the source before repeating a mutation. A batch involving that source/destination stops at the existing safe cancellation boundaries and shows its error. Foundation's internal copy cannot be interrupted in its middle. Completed items remain completed; pending Cut items remain available. Restart desired operations explicitly after checking any reported recovery path. There is no automatic replay. Queued copies support cooperative cancellation during data callbacks and explicit Retry; legacy/Evidence copy cancellation retains its existing boundaries. On this validation host, ExFAT rejects the exclusive rename commit required by the existing safety engine, so Copy and other staged writes can report Operation not supported. The app fails safely and keeps originals; it does not use a fallback that could overwrite a concurrent entry. APFS Copy and folder writes are validated. See PROGRESS.md for exact tested limits.

## Tests and Release build

```sh
xcodebuild -project VieFinder.xcodeproj -scheme VieFinder \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData" \
  -resultBundlePath "${TMPDIR:-/tmp}/VieFinderBuild/FoundationTests.xcresult" \
  CODE_SIGN_IDENTITY=- test

xcodebuild -project VieFinder.xcodeproj -scheme VieFinder \
  -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData" CODE_SIGN_IDENTITY=- build
```

Use a new result-bundle path on each test run; Xcode does not overwrite an existing `.xcresult`. UI tests require a logged-in graphical macOS session with permission to run Xcode UI automation. Unit tests use isolated, disposable preferences domains and synthetic temporary directories. Browser UI tests obtain a folder grant through the native chooser and open one synthetic text file in its default app; they do not terminate that external application or touch existing documents. Test input preserves the clipboard and works independently of the active input method. The Settings tests restore the original logging level.

Keep build products outside cloud/File Provider-managed source folders: injected Finder metadata can make code signing reject generated app bundles. The commands above use temporary local storage; Xcode's default DerivedData location is also appropriate. Ad-hoc signing is for local validation; Xcode disables Hardened Runtime for this signing mode even though it is enabled in the project's normal signing configuration.

## Settings and local diagnostics

Settings (`⌘,`) uses a native grouped sidebar: General (including Interface language), Appearance, File Operations, Storage, Search & OCR, Shortcuts and Diagnostics; with Vietnamese these read Chung, Giao diện, Thao tác tệp, Lưu trữ, Tìm kiếm & OCR, Phím tắt and Chẩn đoán. Defaults apply to new Workspaces/tabs; saved presentation and policies remain authoritative. Appearance is app-local, session restoration can be disabled while retaining the catalog, and Central Search can open either existing provider without starting work. Optional ordinary regular-file Copy/Duplicate verification uses the selected hash algorithm; Copy as Evidence retains SHA-256. The index manager explicitly confirms removal of one Workspace's private OCR data while keeping sources. See [Settings](docs/settings.md) and [ADR-020](docs/adr/ADR-020-grouped-settings-and-captured-defaults.md).

**Chẩn đoán → Mức ghi log** retains Debug, Info (default), Error and Off and the original preference key. All choices persist in sandboxed local preferences. Debug UI tests use disposable UUID-scoped preferences alongside their isolated Workspace store.

Diagnostics use Apple's `OSLog.Logger`, with the app's bundle identifier as subsystem and `application` as category. Use Console.app to filter by this subsystem, or run:

```sh
log stream --level debug --predicate 'subsystem == "com.local.casefinder"'
```

Unified Logging controls local buffering and retention; Info/Debug events are not guaranteed to be retained. Interpolated messages are private and may appear redacted. There are no custom log files, document paths, telemetry, remote upload, or legal audit-trail claims.

## Architecture and scope

See [architecture](docs/architecture.md), [SwiftUI strategy](docs/adr/ADR-001-swiftui-appkit-strategy.md), and [application architecture](docs/adr/ADR-002-application-architecture.md).

The app is sandboxed with user-selected **read/write** file access and app-scoped security bookmarks. See [ADR-004](docs/adr/ADR-004-file-operations-and-write-access.md) for operations/permissions and [ADR-005](docs/adr/ADR-005-independent-panes-and-native-splits.md) for independent panes; ADR-003 records the previous read-only phase. See [ADR-006](docs/adr/ADR-006-workspaces-persistence-and-storage-policy.md) for Workspace persistence, bookmarks, native divider restoration and policy. See [ADR-007](docs/adr/ADR-007-window-ownership-and-session-restoration.md) for window ownership, command routing, native lifecycle and version 1 → 2 session migration. See [ADR-008](docs/adr/ADR-008-storage-sources-and-availability.md) for storage discovery, permissions, volume-loss recovery and public iCloud metadata. See [ADR-009](docs/adr/ADR-009-system-preview-and-selection-metadata.md) for system Quick Look and the selected-item Inspector. See [ADR-010](docs/adr/ADR-010-explicit-streaming-hashes.md) for explicit streaming hashes. See [ADR-011](docs/adr/ADR-011-application-evidence-protection.md) for Evidence Mode. See [Transfer Queue](docs/transfers.md) and ADR-012 for Phase 10. See [Folder Compare](docs/folder-compare.md) for Phase 11. See [Duplicate Finder](docs/duplicate-finder.md) and ADR-014 for Phase 12. See [Batch Rename](docs/batch-rename.md) and [ADR-015](docs/adr/ADR-015-reviewed-batch-rename.md) for Phase 13. Filename Search remains metadata-only; the separate OCR tool is described below.

## Quick Look and Inspector (Phase 7)

Select an item in a file table and press **Space**, or choose **File → Quick Look** / the context menu, to use macOS Quick Look. Space/Escape dismiss the system panel; supported previews and controls depend on macOS. Path fields retain ordinary Space input. Preview follows the owning window's active pane; empty/unavailable selection closes it. Cloud-only items need the existing explicit **Download from iCloud** command before preview. Quick Look waits when only Uploading or an unknown/error status is reported, because those values alone do not confirm local content availability.

Use **Command-I**, **View → Show Inspector** or the toolbar Inspector button to show metadata at the right. Visibility is saved per Workspace. Select one entry for General and File System attributes; images add dimensions/format and available camera/EXIF/GPS, media adds readable track information, and PDFs add page count/version. Missing values are unavailable; protected/corrupt content shows a notice. Multiple selection shows its count. Directory sizes and symlink target content are not computed. Selection changes cancel old reads; there is no automatic content inspection of the entire folder or automatic cloud download.

Quick Look and Inspector keep their selection-based behavior. The separate Evidence, transfer, Search and OCR tools are described below; see PROGRESS.md for verified results and limits.

## Hash (Phase 8)

Select one regular local file, show Inspector with **Command-I**, choose **SHA-256** (default), **SHA-512**, or **MD5 (compatibility)**, then click **Calculate**. Hashing starts only on that action. MD5 is for compatibility, not the primary integrity algorithm. **Cancel** stops the read at a chunk boundary and discards partial results. **Copy Hash** copies only the displayed lowercase hexadecimal value. Results include their calculation time; recalculate after a file changes.

Reads run outside the UI thread in chunks of at most 1 MiB, with actual byte progress. Folders, packages, symbolic links and special files are excluded. Cloud items need confirmed local availability through the existing explicit download flow. A detected edit, replacement or removal while reading fails visibly and keeps no digest. These checks are not a filesystem snapshot and do not prevent an external writer.

Changing selection/pane/Workspace, hiding Inspector or closing its view cancels the read and clears transient results. Other windows have independent hash controls. Results are not saved or automatically restored. Inspector hashing remains an explicit read. Copy verification and reports are supplied separately by Phase 9 as described below.

## Evidence Mode

Phase 9 adds app-wide Evidence Sources, read-only lock badges, protected write commands, Copy as Evidence with SHA-256 verification, and TXT/CSV reports. See [Evidence Mode](docs/evidence-mode.md) for use and limits, and [ADR-011](docs/adr/ADR-011-application-evidence-protection.md) for the architecture. This is app-level protection, not a hardware write blocker or legal evidentiary claim. Phase 10 adds the separate Transfer Queue described below while preserving this verification workflow.


## Transfer Queue (Phase 10)

The bottom queue opens on Copy/Move/Duplicate/Paste/drop and is shared across browser windows. Use **View → Show Transfer Queue** to reopen it. Up to two independent tasks run concurrently; overlapping source/target paths wait. Rows show actual data bytes and measured speed. Preparing/metadata/same-volume rename work has no fabricated byte percentage. Cancel Transfer waits for safe cleanup; Retry creates a fresh checked attempt, and Clear Completed removes finished/skipped history. A failed task retains its error and does not automatically replay. History lasts only for this session; panel visibility is saved per Workspace; no task is persisted or automatically restarted. See [transfer behavior and limits](docs/transfers.md).


## Folder Compare (Phase 11)

Use **Tools → Compare Folders…** to choose two folders and compare metadata recursively without modifying them. Filter Same, Different, Only Left, Only Right or Unavailable. Same metadata does not establish equal content: explicitly calculate SHA-256 for differences or selected regular-file pairs when needed. No whole-tree hash runs automatically. Links are not followed, unreadable scans fail visibly, and results stay transient. See [behavior and limits](docs/folder-compare.md) and [ADR-013](docs/adr/ADR-013-read-only-folder-comparison.md).


## Duplicate Finder (Phase 12)

Use **Tools → Duplicate Finder…** for an explicit recursive read-only scan. Candidates group literal name + size without content reads. Exact mode prefilters by size and streams SHA-256 regardless of filename. Review groups and select files manually; no automatic selection or deletion. Hard-link aliases and links/special items are omitted with counts. Failure/cancellation publishes no partial group, and results remain transient. See [usage and limits](docs/duplicate-finder.md), [ADR-014](docs/adr/ADR-014-read-only-duplicate-review.md) and PROGRESS.md.


## Search and Smart Folders (Phase 14)

Use **Tools → Search…**, **⌘F** or the toolbar Search button. Workspace scope searches the folders saved in all four panes; Current Folder searches the originating pane. Explicit Search combines a literal case/accent-insensitive filename, extension, kind, regular-file byte bounds and inclusive UTC modified-day filters. It reads metadata only, including hidden/package entries, and does not follow links. Failure/cancellation publishes no partial results.

Save conditions as a per-Workspace Smart Folder, reopen/update them from the Sidebar and press Search for fresh results. No query runs automatically on launch; no file copies or results are saved. Confirmed Smart Folder deletion keeps files. Show in Pane validates the result and returns to the originating pane; existing Evidence and storage rules still govern browser operations. See [Search](docs/search.md), [ADR-016](docs/adr/ADR-016-metadata-search-and-smart-folders.md) and PROGRESS.md.

## OCR and indexed text (Phase 15)

Use **Tools → OCR & Indexed Text…** to explicitly queue selected PDF/image documents for local Apple Vision OCR, then search the Workspace’s private page index. Results include source paths, 1-based PDF page/image-frame numbers and snippets. Original documents remain unchanged. See [OCR usage and limits](docs/ocr.md), [ADR-017](docs/adr/ADR-017-local-vision-ocr-and-page-index.md) and PROGRESS.md.


## Advanced Document Tools (Phase 16)

Use **Tools → PDF Tools…** to explicitly load PDF/image inputs, review/reorder/rotate/extract pages, merge them into a new PDF or split each page into a new folder. **Tools → Archive Browser & ZIP…** browses ZIP/TAR/GZIP without extracting files, extracts selected/all members into a new folder and creates ZIPs from the captured browser selection. All outputs require new names and retain existing Evidence/storage rules; original sources remain unchanged. See [usage and limits](docs/document-tools.md), [ADR-018](docs/adr/ADR-018-new-document-derivatives-and-system-archives.md) and PROGRESS.md for measured status.
