# ADR-020 — Grouped native Settings and captured defaults

Date: 2026-11-11. Status: accepted and implemented; final build and full regression validated on 2026-11-12 (PROGRESS.md, Release-06 / All-04).

## Context

The user approved the “Theo nhóm” Settings mockup after the Documents Workspace presentation. This is an authorized Settings extension after Phases 0–16, with all existing tools retained. The mockup is design input; implemented behavior and prior safety decisions remain authoritative. In particular, ADR-012's two-worker queue remains unchanged rather than adopting the mockup's inaccurate serial-queue description.

## Decision

Keep SwiftUI's native Settings scene. A native sidebar List selects General, Appearance, File Operations, Storage, Search & OCR, Shortcuts or Diagnostics; grouped Forms use semantic system appearance, normal keyboard navigation and accessibility identifiers. SettingsViewModel mediates all bindings and index actions. SettingsService owns small, typed, application-local UserDefaults preferences; the original diagnostics.loggingLevel key is retained. Reading defaults does not write or repair preferences. Unknown enum values and malformed Boolean values use safe defaults without overwriting stored data. No third-party dependency, entitlement or MASTER_SPEC change.

The composition root injects the same settings service into WorkspaceLibrary and SettingsViewModel. Only new Workspaces consume default layout, Inspector/Shelf visibility and storage policy. Only newly created browser tabs consume default view mode and hidden-file visibility. Restored tabs retain their stored presentation. Optional showHiddenFiles on SavedBrowserTab extends archive v4 without changing its version, required fields, Evidence validation or single-writer/migration strategy; absence means the previous hidden-file behavior. Older applications can ignore this optional display field. Scoped grants remain the authorization boundary.

Restore Previous Session defaults on. When off, launch still loads and validates the complete catalog, bookmarks and Evidence protection, but opens one newly created empty Workspace instead of enumerating the previous session's folders. Saved Workspaces and their presentation remain available in the sidebar. Each such launch creates a named Workspace using the normal catalog rules. It does not silently reset, delete or rewrite old Workspace records to empty paths. Changes take effect on the next application launch.

Appearance changes the application's public NSApplication.appearance, with System following macOS. It does not change a system appearance preference. Existing Debug-only test appearance overrides remain. New hash inspectors seed their algorithm from Settings; an active inspector's selected algorithm/request is not retargeted. Central Search consumes its default when opened and prepares either existing provider without starting a scan/OCR; Command-F retains the advanced filename tool.

Opt-in verification applies to ordinary queued Copy/Duplicate regular files, including Shelf submissions. Capture the algorithm once at submission; pending work/conflict retries/Retry retain that capture. A service decorator composes unchanged HashService and the guarded operation pipeline. Compare observed source entry stamps across the copy and verify the actual committed destination, including Keep Both. Require valid selected-algorithm digests, matching data-fork byte counts/hashes and unchanged observed entries. Directories/packages/links keep ordinary transfer behavior and receive no verified-tree claim. Move is unchanged. Copy as Evidence keeps its separate SHA-256 workflow, reports and exclusive gate.

A post-commit hash failure/cancellation retains the destination and reports incomplete verification for explicit inspection/retry; it must not silently remove a committed copy or present it as verified. Queue history remains transient, reservations/concurrency/conflicts/scopes remain owned by TransferManager, and actual copy progress remains distinct from verification. MD5 remains visibly compatibility-only. These are historical observations with the existing external-writer/provider/parent-path limits, not immutable snapshots or forensic acquisition.

Settings index management uses the existing OCRIndexing service and real Workspace IDs. Listing reads only private summaries on the index actor. Clear captures the reviewed Workspace and holds the existing global operation lease from confirmation through service settlement, excluding concurrent mutations/OCR/normal Quit. Cancel and failure release admission. Clear removes only that Workspace's private OCR text/mappings, retaining source documents and other indexes; errors remain visible. No new index implementation or automatic discovery/indexing is added.

Trash confirmation, conflict review, queue concurrency, Evidence protection, native folder grants and iCloud download behavior are displayed as existing rules. Settings supplies no global bypass, permanent-delete switch, shortcut editor or cloud synchronization engine.

## Validation and limits

Unit/integration coverage includes preference round trips and malformed values, restored/new Workspace and tab isolation, real hidden-file listings, restoration-off retention, default search admission, real hash verification/retained failures and index-clear lease ownership. Native UI tests cover grouped navigation, appearance, preference persistence, retained Workspace presentation, verification and real OCR-index clearing. Complete current build/test results and warning analysis belong in PROGRESS.md; this decision alone is not completion evidence.

Release always uses the real sandboxed preferences. Debug UI tests derive a disposable preference suite from their existing UUID Workspace-store override, avoiding writes to user preferences. No installed application is replaced by this source/build/test request.
