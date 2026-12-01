# Current Phase

**Phase 16 — Advanced Document Tools: COMPLETE. Phases 0–15 preserved. Work stops at Phase 16.**

Original completion review: **2026-11-06**, Asia/Ho_Chi_Minh. The complete All-01 test run finished on **2026-11-05 at 23:12:55 +0700**. That review verified those results and the then-unchanged tested source. The later user-authorized local installation found and fixed a Phase 16 path-alias issue; the current installed revision and its separate validation are recorded under **Local Release installation** below. All-01 remains evidence for the earlier revision, not a complete UI rerun of the installation fix. The final installed-source revision subsequently passed all 52 UI functions in UI52-01; see the latest regression record below.

Latest follow-up: **2026-11-30 rarely used features removed at the user's request (PDF/ZIP tools, OCR, Duplicate Finder, Folder Compare, saved searches, pane tabs, four-pane layout, Gallery, MD5/SHA-512, Diagnostics/Shortcuts settings); Workspace format 5 with migration; unit target 252/252 PASS; native UI target edited but NOT run.** Details are in the last section.

Earlier follow-up: **2026-11-25 main-window refresh, Liquid Glass, VieFinder rename and icon, new sidebar and English/Vietnamese localization implemented (ADR-021); unit target 331/331 PASS; native UI target NOT rerun since 2026-11-12.** Release b6b44f6 is installed at `/Applications/VieFinder.app`; the project moved to `~/Developer/VieFinder`. Details are in the last section.

Older follow-up: **2026-11-12 the 26 Settings QoS warnings are analyzed; no causal CaseFinder-owned wait found. New complete QoSSettings All-01 regression PASS: 328 unit functions + 63/63 UI functions, 391 unique functions / 405 executions, 0 failed/skipped.** All 26 warnings remain on the same framework paths; they are not claimed eliminated. Release-06 remains installed at `/Applications/CaseFinder.app`, with original bytes, modes, entitlements and valid signature. Phases 0–16 and Documents Workspace remain preserved; the final audit record is at the end.

MASTER_SPEC.md was read completely with PROGRESS.md, the current tree, architecture and ADR-001–017 before implementation. All 158 Phase 15 files matched the prior validated manifest. The private mode-0600 baseline ZIP remains under `~/Library/Caches/CaseFinder-Phase16-20261105-01a144d2/`; its hashes are in ignored `build/phase16-validation/phase15-baseline.json`.

## Delivered scope

- **PDF Tools:** explicit PDF/image loading, native Add PDF / Images chooser, page selection, reordering, 90-degree rotation and removal from the plan; merge/export all pages, extract selected pages, split into one PDF per planned page, and images-to-PDF. All operations create new derivatives and retain originals.
- **Archive Browser:** ZIP, TAR, TAR.GZ/TGZ and standalone GZIP listing, folder navigation, selected extraction and complete extraction. Listing creates no extracted files. A complete extraction publishes one new folder only.
- **ZIP:** create from the captured browser selection, including regular files, hidden/package contents and empty directories. Unicode names have explicit UTF-8 ZIP headers, independently verified outside the application.
- **Existing architecture:** Sendable values/protocols, service actors, an owner-window MainActor ViewModel and native SwiftUI sheet. Native panels stay with the owner. Writes hold the existing global operation lease through completion, cleanup and pane refresh. Existing Evidence and storage-policy guards check actual destinations before staging and commit. No plan, listing, output draft or executable job replays after launch.
- **Output safety:** read-only source descriptors and source-change checks; private owned staging; exclusive new-name commit; existing files/links/directories refused. Cancellation or invalidation does not publish partial trees or overwrite an output. A successful commit remains successful if cancellation arrives afterward.

PDF composition uses Apple PDFKit, ImageIO and Core Graphics. Archives use macOS system libarchive.2 through a small system C module declaring the public interfaces used. No third-party implementation, binary, package dependency, subprocess, network feature or new entitlement was added. See [document tools](docs/document-tools.md), [architecture](docs/architecture.md) and [ADR-018](docs/adr/ADR-018-new-document-derivatives-and-system-archives.md).

## Fixes verified before completion

- Fixed project registration and Swift 6 task-capture ownership compiler errors encountered during initial builds.
- Corrected only the new UI test helper to use the native SwiftUI table's actual accessibility cells. Corrected a new directory-URL guard to accept equivalent standardized paths with/without a trailing slash. Existing tests were not weakened or edited.
- Added a combined 40-megapixel image-raster budget per PDF export in addition to byte/page limits.
- Normal sandboxed Release testing exposed a file-only chooser grant whose parent directory was inaccessible. The source reader now falls back only on parent-open EACCES/EPERM to the individually granted read-only, no-follow file, retaining lstat/fstat/path-stamp checks. It does not request broader folder access.
- Independent Python ZIP readback exposed a missing UTF-8 filename flag despite correct UTF-8 bytes. The writer explicitly sets ZIP hdrcharset=UTF-8 without changing the process locale. Final unit tests inspect both local and central ZIP headers; normal Release output passes independent Unicode-name, CRC and byte checks.

## Original completion build and complete test results

Environment: macOS 27.2 (26B123), Xcode 27.2 (27B52), Swift 6 with complete concurrency checking and warnings treated as errors. Deployment target remains macOS 14. All-01 ran the entire shared CaseFinder scheme with no test filtering.

| Check | Verified result |
| --- | --- |
| Debug build and test compilation | PASS; zero Swift compiler warnings/errors in reviewed passing logs |
| Release-05 | PASS; universal arm64 + x86_64; strict signature verification on all architectures |
| New final unit coverage, Units-05 | 27/27 functions PASS |
| Focused native workflow, Focused-03 | 3/3 new UI tests PASS; its 26 unit functions also passed before the final UTF-8 regression test was added |
| All-01 unit tests | 291 functions in 39 suites; 303 executions including parameterized cases; PASS |
| All-01 native UI tests | 52/52 PASS, including the three new Document Tools tests |
| All-01 combined | **343 test functions, 355 executions, 0 failures, 0 skipped** |
| Final UI attachment review | Four PDF/Archive screenshots reviewed in Light/Dark Mode; native controls and scrollable sheet legible |
| Normal sandboxed Release acceptance | PASS for the scenarios below |
| Frozen code/project input audit | All 139 inputs unchanged from final Release/full test source |

All-01 took approximately 37 minutes 7 seconds. Unit tests took 26.594 seconds; native UI tests took 2,187.181 seconds. Between that run and the original completion checkpoint, only status documentation changed. The later installation fix and its new regression test are recorded separately below.

New unit coverage includes actual PDF order/text/rotation/page counts and rendered pixel checks, images and raster budgets, encrypted/corrupt/oversized sources, source changes, unsafe/existing output names, cancellation and late authorization; ZIP/TAR/TGZ/GZIP round trips, UTF-8 headers, malformed CRC, traversal/absolute paths, links/special entries, case/Unicode/implicit-parent collisions, stale listings, entry/data/depth limits, and output-inside-source refusal. ViewModel tests cover explicit work/no replay, page edits, owner/admission rules, lease settlement, late results and unmount. Actual Evidence and storage-policy authorization are exercised. The complete suite retains all previous regression coverage.

## Normal Release acceptance and preservation

Release acceptance used the normal sandboxed app without Debug overrides, disposable synthetic fixtures and native choosers. It verified:

1. Merge two PDFs plus an image and an additional individually granted PDF into five pages; reorder and rotate; extract a selected page; split all pages. Independently parse text/page order/rotation/count and render all five pages. Every rendered page was visually reviewed, including the actual image page.
2. Create and browse ZIP, navigate the nested folder, extract selected and all entries, retain empty folders, and read outputs back. Independent Python zipfile checks passed CRC, payload bytes, Vietnamese filename and UTF-8 flag checks on the final Release ZIP.
3. Browse/extract TAR, TGZ and standalone GZIP through native file-only grants.
4. Refuse output into an Evidence Source, permit a derivative in an unprotected destination, and refuse an existing output name. Source bytes remain unchanged.
5. Normal Quit/relaunch retains the normal Workspace/Evidence state but starts no document plan, archive listing or job again.

Fixture source bytes, size, nanosecond modification/change times, birth time, device/inode, mode/flags, xattrs/resource forks and input-directory metadata matched their baseline after acceptance. The original actual sandbox Workspace archive bytes/mode, logging preference and pre-existing private OCR indexes were restored and verified again after the complete test run. Native fixtures were removed and CaseFinder was closed. No installed application, other application session or system-security configuration was changed.

Release is locally ad-hoc signed for validation, not a notarized/public-distribution release. Its three entitlements remain byte-identical: app sandbox, app-scoped bookmarks and user-selected read/write access. Runtime validation occurred on this Apple Silicon host; Intel and macOS 14 have build compatibility validation only.

## Warning review and remaining limits

- **Zero Swift compiler warnings/errors** in the reviewed successful Debug, final unit/focused, Release and complete-test logs. App Intents metadata-extraction skip notices occur in some build logs because the app has no App Intents dependency.
- All-01 records **19 runtime QoS priority-inversion warnings**: 16 associated with unchanged earlier-phase UI tests, matching the Phase 15 test names, and three associated with the new Document Tools UI tests. Xcode reports `[Internal]` and `<unknown>:0`, without an application source location. All tests passed. No causal application fix or warning-free runtime is claimed; the warnings remain documented in `runtime-warning-review.json`.
- The host also emits CoreSimulator version and existing Vision diagnostic messages. No system-service, framework or security-setting changes were made to suppress host diagnostics.
- PDF limits: 100 inputs, 256 MiB combined source bytes, 2,000 pages/frames, 4,000-pixel longest image edge, 40 megapixels combined image rasters per export, 512 MiB per encoded PDF. Framework/parser memory and blocking-call duration are not bounded by these limits.
- Archive limits: 8 GiB archive input, 10,000 headers/entries (including ignored TAR root headers), 20,000 implicit path nodes, 64 path components, 4,096 path bytes/255 bytes per component, 4 GiB declared/actual expanded data or ZIP input data. Unsafe, encrypted, linked and special entries fail visibly. RAR/7z and password workflows are unsupported.
- PDF derivatives do not retain digital-signature validity or promise preservation of forms, links, outlines, attachments, metadata or compression. ZIP stores data forks/relative names; it is not Copy as Evidence and does not retain source resource forks, ACLs or xattrs in the archive. Originals remain the reference.
- Source checks detect observed changes; they do not freeze external writers/providers or create immutable filesystem snapshots. File-only grants have the documented direct-file parent-prefix race limit. An abrupt termination, unmount or external path/permission change can leave an identity-owned `.CaseFinder-Document-*` stage for manual inspection. Existing Phase 6 exclusive-rename filesystem compatibility limits still apply. These are documented limits, not unimplemented Phase 16 features.

## Files and previous-phase audit

**13 created, 10 modified, 0 deleted**, compared with the captured Phase 15 baseline. Of 158 baseline files, 148 remain byte-identical. All 38 prior test files, MASTER_SPEC.md, ADR-001–017, Workspace schema/store and entitlements are unchanged. All prior service implementations are byte-identical except FolderCompareService's optional metadata-walker entry limit; its Int.max default and all other traversal/comparison code are unchanged. Existing callers retain their prior behavior. Integration changes add the new tool to menus, ownership, modal/operation admission and unmount handling.

Created:

- `CaseFinder/Models/DocumentTools.swift`
- `CaseFinder/Services/DocumentFileIO.swift`
- `CaseFinder/Services/PDFToolsService.swift`
- `CaseFinder/Services/ArchiveService.swift`
- `CaseFinder/Services/DocumentPanels.swift`
- `CaseFinder/ViewModels/DocumentToolsViewModel.swift`
- `CaseFinder/Views/DocumentTools/DocumentToolsView.swift`
- `CaseFinder/Utilities/SystemArchive/SystemArchive.h`
- `CaseFinder/Utilities/SystemArchive/module.modulemap`
- `CaseFinder/Tests/Unit/DocumentToolsTests.swift`
- `CaseFinder/Tests/UI/DocumentToolsUITests.swift`
- `docs/adr/ADR-018-new-document-derivatives-and-system-archives.md`
- `docs/document-tools.md`

Modified:

- `CaseFinder.xcodeproj/project.pbxproj`
- `CaseFinder/App/AppCommands.swift`
- `CaseFinder/Services/FolderCompareService.swift`
- `CaseFinder/ViewModels/PaneContainerViewModel.swift`
- `CaseFinder/ViewModels/WorkspaceLibrary.swift`
- `CaseFinder/ViewModels/WorkspaceViewModel.swift`
- `CaseFinder/Views/MainWindow/MainWindow.swift`
- `PROGRESS.md`
- `README.md`
- `docs/architecture.md`

## Validation evidence

Full logs, xcresults, raw accessibility artifacts and state backups remain in the private cache, outside the FileProvider-backed repository:

`~/Library/Caches/CaseFinder-Phase16-20261105-01a144d2/`

- `All-01.xcresult`, `all-01.log`: final complete run.
- `Units-05.xcresult`, `units-05.log`: final focused unit run.
- `Focused-03.xcresult`, `focused-03.log`: focused native workflow.
- `release-05.log`; `ReleaseDerivedData/Build/Products/Release/CaseFinder.app`: validated universal Release.
- `PrivateStateEvidence/`: restricted original-state evidence; `Rendered/`: synthetic rendered PDF pages. Raw accessibility/state evidence is not copied into the repository.

Ignored `build/phase16-validation/` contains `final-checks.json`, `all-01-summary.json`, `warning-review.json`, `runtime-warning-review.json`, `source-audit.json`, `walker-extension-review.json`, `frozen-code-manifest.json`, `validated-source-manifest.json`, `release-signature.json`, `release-observation.json`, `release-cleanup.json` and `screenshot-review.json`, plus reviewed synthetic screenshots and PDF page renders. The final source manifest covers 171 source/documentation files. The repository's pre-existing untracked Git state was retained; no commit, push or app installation was performed.

**Phase 16 is complete. No work beyond Phase 16 was started.**

## Local Release installation — 2026-11-06

**Installed and validated:** `/Applications/CaseFinder.app`, version **0.1.0 (1)**, universal **arm64 + x86_64**. The user explicitly authorized a fresh Release build, installation with rollback retention and main-function checks. No application existed in `/Applications` or `~/Applications` at the start. The previously validated Phase 16 Release was retained as the rollback application at:

`~/Library/Application Support/CaseFinder/Install Backups/20261106-114825-before-latest-release/CaseFinder.app`

The rollback bundle matches the prior Release manifest and passes strict signature verification. The initial freshly installed candidate is also retained in the private installation cache as `InitialInstalledCandidate.app`. The final installation used a verified staged bundle and atomic application exchange. Installed bundle contents match the final fresh Release build. Final executable SHA-256:

`d0d1d3ccdaf0b4ff6338ae92d52344c9304d2dc04a455b45b9c23adfbe417563`

### Installation-discovered fix

Native NSOpenPanel can return `/private/tmp/...`, while Foundation standardizes that URL to `/tmp/...`. Comparing the URL directly with standardizedFileURL incorrectly refused a valid selected archive (and could also refuse PDF inputs). DocumentReadFile now validates an absolute file path without dot/traversal components and retains the original granted URL. Existing no-follow descriptors, regular-file checks, fingerprints, parent identity checks and authorization are retained. ZIP input validation uses the same predicate. No additional permission or security-setting change was introduced.

Only `DocumentFileIO.swift`, `ArchiveService.swift` and the new Phase 16 `DocumentToolsTests.swift` changed after the original completion checkpoint; Phases 0–15 remain unchanged. The added regression exercises actual PDF inspect/export and ZIP create/inspect/extract using equivalent file URLs that differ from their standardized URL representation. Its first fixture attempted a write outside the unit-test sandbox and failed on permission; it was moved into the allowed fixture directory without adding an entitlement. That failed attempt remains in the evidence rather than being described as a successful full run.

### Installation acceptance validation

| Check | Result |
| --- | --- |
| Fresh final universal Release build | PASS; zero Swift compiler diagnostics |
| Strict all-architecture signature, installed/build parity and original three entitlements | PASS |
| PostInstall-02, all unit tests | **292 functions / 304 executions, 39 suites, 0 failures, 0 skipped — PASS** |
| PostInstall-01, Document Tools native UI tests | **3/3 PASS**: Evidence, Dark Mode and Light Mode |
| Application inputs of passed UI build vs final installed build | Byte-identical; only the failed new unit fixture was corrected afterward |
| Native installed-app acceptance and independent output readback | PASS for the scenarios below |
| Original four-pane Workspace, paths and saved grants after restoration | Opens successfully from `/Applications` |
| Rollback retained; original archive/preferences/indexes restored; fixtures removed | PASS |

PostInstall-01 as a whole failed only its first, sandbox-incompatible new unit fixture; all three UI functions passed. PostInstall-02 passed every unit function after correcting that fixture. At installation acceptance, post-fix coverage was the full unit suite plus three focused native UI functions and installed-app checks; All-01 was the earlier pre-fix UI checkpoint. The subsequent complete post-fix 52-function run is recorded below. The focused UI run records three `[Internal]` QoS warnings without application source locations. Compiler diagnostics are empty. No warning-free runtime or public-distribution/notarization readiness is claimed.

The installed final application passed native startup/Quit/relaunch, independent pane browsing and saved-layout restoration, Move through Transfer Queue with actual source removal/destination refresh, session history clearing without replay, Inspector PDF metadata and matching SHA-256, two-page Quick Look, Evidence protection/persistence with destructive commands disabled, Workspace filename Search, Exact SHA-256 Duplicate Finder, two-page OCR indexing and page-one text search, Folder Compare metadata plus SHA-256 classification, and two-file Batch Rename Preview/Apply/Undo. The initial fresh candidate also passed second-Workspace window/Settings and Copy checks on modules unchanged by the path fix.

Document acceptance verified native `/private/tmp` file selection after the fix, ZIP's nine-member listing and nested folder navigation, all/selected extraction, and PDF load/export. Independent readback verified ZIP CRC, every payload and UTF-8 Vietnamese filename; all/selected extraction paths and empty directories; merged PDF text/order/rotation/image page, selected extraction and four split PDFs, plus the final installed app's new two-page PDF. Copy/Move contents and original names restored by Undo were checked from actual files.

All synthetic source bytes, modification times and prior xattrs remained unchanged. One metadata exception was observed during native Quick Look QA: synthetic `Source/A.pdf` gained `com.apple.quarantine` and a new ctime. The attribute was retained; no metadata-immutability claim or security-attribute removal was made. All other measured source attributes matched. This occurred only in disposable test data. The actual original Workspace archive bytes/mode, all original preferences, and pre-existing OCR indexes were restored and verified after opening the original session. Only the synthetic Workspace's OCR index was removed. Temporary fixtures were deleted, and the app was closed after validation to leave the original archive intact.

Current evidence is in ignored `build/release-install-20261106-114825/`: `installation.json`, `validation.json`, `native-observations.json`, `native-output-and-restoration-checks.json`, `warning-review.json`, `path-alias-fix.json`, final bundle/source manifests and the recorded metadata exception. Full build/test logs, PostInstall-01/02 xcresults, source snapshots and restricted original-state backups remain in private `~/Library/Caches/CaseFinder-Install-20261106-114825/`. The final Release product is under `PatchedReleaseDerivedData/Build/Products/Release/CaseFinder.app` there. No commit, push, additional feature phase or system-security change occurred.

## Complete post-fix UI regression — 2026-11-06

**UI52-01: 52/52 UI test functions PASS, 52 executions, 0 failures, 0 skipped, 0 expected failures.** This run selected the entire CaseFinderUITests target, with no individual class/function exclusions and parallel testing disabled. Its 52 completed test identifiers exactly match the source inventory across 17 UI test classes. It tests the final code after the /private/tmp fix, including all existing Phases 0–16 UI coverage.

Finished: **2026-11-06T13:06:29.039000+07:00**, Asia/Ho_Chi_Minh. Result-bundle elapsed time: 2480.559 seconds. The shared scheme's Debug test configuration and local ad-hoc test signing were used; this is source-level UI regression, distinct from the normal installed Release acceptance recorded above. The exact xcodebuild arguments are retained in the private cache's command.json.

| UI test class | Result |
| --- | --- |
| BatchRenameUITests | 3/3 PASS |
| DocumentToolsUITests | 3/3 PASS |
| DuplicateFinderUITests | 2/2 PASS |
| EvidenceUITests | 3/3 PASS |
| FileBrowserUITests | 4/4 PASS |
| FileOperationsUITests | 5/5 PASS |
| FileSearchUITests | 3/3 PASS |
| FolderCompareUITests | 2/2 PASS |
| FoundationUITests | 5/5 PASS |
| HashUITests | 2/2 PASS |
| MultiPaneUITests | 4/4 PASS |
| MultipleWindowUITests | 4/4 PASS |
| OCRUITests | 3/3 PASS |
| PreviewUITests | 2/2 PASS |
| StorageUITests | 2/2 PASS |
| TransferUITests | 2/2 PASS |
| WorkspaceUITests | 3/3 PASS |

All **139 frozen code/project inputs** remained byte-identical before and after the run. No production code or test helper changed, and no test was weakened or skipped. The prior PostInstall-02 full unit result (292 functions / 304 executions) still matches these exact source inputs. Only this status document and ignored validation evidence changed for the UI rerun.

The installed /Applications/CaseFinder.app still matches its validated Release bundle manifest, including files, links and modes; executable SHA-256 remains d0d1d3ccdaf0b4ff6338ae92d52344c9304d2dc04a455b45b9c23adfbe417563. Installed and rollback signatures pass strict verification on all architectures, with the original three entitlements. No new Release build/reinstallation was required because application inputs did not change. The rollback application under ~/Library/Application Support/CaseFinder/Install Backups/20261106-114825-before-latest-release/ remains intact.

Warning review: **0 Swift compiler diagnostics**. The result bundle reports **19 runtime QoS priority-inversion warnings**, with no application source location. Warning test names match the earlier complete run: true. These are recorded rather than described as fixed or silently suppressed. All 52 tests passed.

The actual original Workspace archive bytes/mode and pre-existing OCR index payloads/modes matched their pre-run snapshots. Native folder panels changed only NSOSPLastRootDirectory; that reviewed transient preference was restored, and all original app preference values and mode were verified. Logging preference was unchanged. No newly created fixture directories remained under the known UI-test fixture prefixes. CaseFinder was closed at the end; the installed app and rollback were preserved. No other application's session or system-security configuration was changed by the audit.

Evidence: ignored build/ui52-20261106-122414/ contains frozen-source-inputs.json, expected-ui-tests.json, test-results.json, test-summary.json, warning-review.json, final-checks.json and the final source manifest. Full ui52-01.log, UI52-01.xcresult and restricted state backups remain outside the FileProvider repository in private ~/Library/Caches/CaseFinder-UI52-20261106-122414/. Raw screenshots/accessibility artifacts remain in that private result bundle.

**Phase 16 remains complete. No later feature phase was started.**

## Runtime QoS investigation and rerun — 2026-11-07

**Diagnosis: all 19 baseline warnings analyzed; no CaseFinder-owned blocking path found. New full regression: PARTIAL, awaiting recovery of the host XCTest session.** Production source, tests, scheme, entitlements and all 139 frozen code/project inputs are unchanged. Only this status document and the new [runtime QoS analysis](docs/qos-runtime-analysis.md) changed in source documentation.

The legacy UI52-01 test summaries retain call stacks that the modern summary does not show. Every warning includes Foundation's `NSConditionLock lockWhenCondition:beforeDate:` called by AppKit's `_getDataDetectorsScanner`. Correct symbolication matched recorded image UUIDs and relative offsets; old absolute ASLR addresses were not reused across processes.

| Baseline warning path | Warning summaries | Evidence |
| --- | ---: | --- |
| Native Services menu, accessibility inspection | 13 | AppKit Data Detectors filtering, Services population and `NSMenu(Accessibility) _openForInspection:` |
| Native Services menu, event/key handling | 4 | Same scanner/Services path through native event processing |
| Native text checking / field editor | 2 | AppKit `NSSpellChecker`, `NSTextCheckingController` and first-responder changes in two Workspace tests |
| **Total** | **19** | No CaseFinder worker, lock, service operation or business method in the captured blocking paths |

Exported unified logs contain 29 actual runtime events (22 Services / seven text-checking), including repeated events within tests. These are distinct from the 19 xcresult warning summaries. The recorded CaseFinder frames resolve only to SwiftUI application bootstrap. The source review also checked the short OCR read-failure and transfer-progress locks, cooperative transfer waits, Quit confirmations and menu construction. No causal application fix was identified. The warnings are real framework-owned waits observed inside CaseFinder on this host; they are not declared false positives or universally attributed to every macOS version. The checker and normal native behavior remain enabled.

A separate stock SwiftUI control app built successfully, but its UI test failed before execution with `Timed out while enabling automation mode`. Its native window and Services menu could be inspected afterward. That is an inconclusive independent reproduction, not proof of a warning-free control or a reproduced framework defect.

### New execution results and blocker

All runs below used the entire shared CaseFinder scheme, Debug configuration, local ad-hoc signing and parallel testing disabled, without test exclusions. They are in the new QoS cache, separate from earlier runs also named All-01.

| Run | Observed result |
| --- | --- |
| QoS All-01 | **292 unit functions / 304 executions in 39 suites PASS**, 26.372 seconds, zero failed/skipped; UI runner then stalled before its first test |
| QoS All-02 | Hosted test process stalled before executing tests; sample shows XCTest waiting in `_prepareTestConfigurationAndIDESession` / `XCTFuture` |
| QoS All-03 | No test started; cancelled after the unsuccessful host-service recovery attempt |
| New full UI regression | **NOT COMPLETED: 0/52 functions started**; no new UI PASS result is claimed |
| Debug/test build diagnostics | Zero Swift compiler warnings/errors; App Intents metadata-extraction skip notices remain informational |

The first run's unit-only xcresult summary labels its recorded tests “Passed”; that does not mean its unstarted UI target passed. Only those 292 unit functions are counted here. The last complete UI regression remains UI52-01 on 2026-11-06, on byte-identical application/test inputs.

Samples and scoped logs show a wait for the XCTest configuration/IDE transport, separate from the Data Detectors warning stacks. Only this task's stalled build/runner processes were cancelled. A graceful request did not restart the current-user test service; macOS refused its launchctl restart with `Operation not permitted while System Integrity Protection is engaged`. No protection, permission, checker or system-service configuration was changed. A normal Mac restart was requested from the user after preserving diagnostics; it was not initiated automatically because other applications were open. A new complete run remains required after the host session recovers.

### Application and user-state preservation

The installed `/Applications/CaseFinder.app` remains byte-for-byte/file-mode identical to the validated final Release manifest. Its executable SHA-256 remains `d0d1d3ccdaf0b4ff6338ae92d52344c9304d2dc04a455b45b9c23adfbe417563`. Installed and rollback applications pass strict signature verification on both architectures, with the same three original entitlements. The retained rollback remains:

`~/Library/Application Support/CaseFinder/Install Backups/20261106-114825-before-latest-release/CaseFinder.app`

Actual Workspace archive and preferences bytes/modes match their pre-run snapshots; original OCR index inventory is unchanged. CaseFinder and this task's runners are closed. No Release rebuild or replacement was performed because no application code changed. No subsequent feature phase, commit or push was started.

Private raw stacks, logs, samples, control project, xcresults and original-state snapshots are under `~/Library/Caches/CaseFinder-QoS-20261107-053303/`. Ignored `build/qos-20261107-053303/` contains reviewed classification, test summaries and integrity checks. [The analysis](docs/qos-runtime-analysis.md) records all 19 test names, the symbolication method, application review and limitations. **The new complete-suite rerun remains pending; this follow-up is not recorded as a full test pass.**


## Approved Documents Workspace implementation — 2026-11-07

**COMPLETE — approved scope implemented; final Debug/full test suite and universal Release PASS.** Phases 0–16 are preserved. MASTER_SPEC is unchanged; no later feature phase or unrelated engine was started.

### Delivered behavior and architecture

New Workspaces default to two side-by-side panes, Inspector and File Shelf; decoded Workspaces retain their saved presentation. Added independent pane tabs (up to 16 per pane), persisted per-tab view modes/history, lazy restoration, transient pane zoom/restore, breadcrumbs, native Workspace/view/layout toolbar controls, a known-command palette, selected-file Quick Look preview and shared Shelf/Transfers drawer. Four-pane review and all existing tool sheets remain. Central Search switches between the existing filename/metadata service and explicitly indexed Workspace OCR text; no automatic OCR/indexing is added.

List retains NSTableView; Icons use NSCollectionView, Columns show a bounded parent/current hierarchy, and Gallery/Inspector preview selected regular local files up to 64 MiB. New Tab is Command-T; Close Pane Tab is Control-Command-W, preserving native window Close/Close All. Control-Command-F opens central Search; Command-F retains advanced filename Search; Control-Command-P opens Commands.

Shelf contains session-only metadata references. A native review binds sources/destination/Workspace/pane/tab; transfer starts after sheet dismissal and rechecks every source attempt through the existing queue, conflict, policy, Evidence, staging and commit pipeline. Collection/removal keeps originals. Archive v4 adds validated tabs and Shelf visibility while reading v1–v3; exact legacy bytes are backed up privately as `workspaces.pre-v4-<UUID>.json` before the first v4 write. Older applications require the corresponding old archive when rolling back.

No third-party dependency, entitlement expansion, Pause/Resume, queue reordering, generic Undo, Merge/Sync, destructive duplicate cleanup, SFTP, language parser, custom sidebar grouping or expansion beyond four panes. See [ADR-019](docs/adr/ADR-019-documents-workspace-presentation.md), [architecture](docs/architecture.md) and the [implementation report](docs/design/documents-workspace-implementation-2026-11-07.md).

### Final validation

| Check | Final result |
| --- | --- |
| Full shared scheme, All-02 | **PASS**, 2026-11-07; both targets, parallel testing disabled, no exclusions |
| Unit target | **309 functions / 321 executions in 43 suites PASS**, 27.003 seconds; 17 new functions |
| Native UI target | **58/58 functions PASS**, 0 failed/skipped, 2810.688 seconds; all 52 prior functions plus 6 new |
| Combined xcresult | **367 unique functions / 379 device executions PASS**, 0 failed/skipped/expected failures |
| Final Release-03 | **BUILD SUCCEEDED**, universal arm64 + x86_64, original three entitlements, strict signature valid on both architectures |
| Compiler review | **0 Swift compiler warnings/errors** in final Debug/test and Release logs; App Intents metadata-skip and host CoreSimulator notices remain informational |
| Release ZIP | Re-extracted outside the synced folder; signature PASS, every file byte/mode matches the build |
| Native visual review | Light default, Dark Gallery and central Search inspected; synthetic screenshots retained |
| Frozen inputs | **153/153 code/project inputs unchanged** between the final builds/tests and handoff |

Actual execution was on this ARM64 Mac, macOS 27.2 (26B123), Xcode 27.2 (27B52), with local ad-hoc signing. Intel/macOS 14 runtime and public notarized distribution are not claimed.

All-01 executed the whole earlier revision (307 unit functions PASS; UI 42 PASS / 16 FAIL). Repairs addressed inherited accessibility IDs, controls placed under the Dock after window growth, Icons mouse/keyboard/context-menu routing, tab hit regions and the new Close Tab shortcut's collision with native Close All. Legacy assertions were adapted to new-Workspace defaults without removing their functional/data checks. Targeted repairs and then All-02 confirmed the fixes. The earlier host XCTest transport blocker recovered; no system protection, permission, checker or service configuration was bypassed.

Final UI coverage includes native defaults/tabs/restoration/view modes/zoom/palette, Shelf review/Copy/Keep Both/reference removal/Evidence Move denial, real Vision OCR through the persisted index and central page/snippet/reveal path in Light/Dark, and all earlier browser/operations/Workspace/windows/storage/Quick Look/Hash/Evidence/Transfer/Compare/Duplicates/Batch Rename/Search/document-tool workflows.

### Runtime warnings and delivery limits

All-02 retains **24 QoS runtime warning summaries**, distinct from **42 actual runtime events**. Every event includes the same Foundation `NSConditionLock` / AppKit Data Detectors scanner wait, verified by image UUID/relative offset. Exact final Debug-image symbolication shows application bootstrap frames; one event also passes through the existing `FileTableView.Coordinator.focusIfRequested` → native first-responder path. That source file is unchanged. No CaseFinder-owned worker/lock was found in the captured wait. No speculative workaround or checker suppression was applied; these warnings are not claimed eliminated. See the follow-up in [runtime analysis](docs/qos-runtime-analysis.md) and ignored `runtime-review-final.json`.

A bare app copied into the synced Documents project acquired FinderInfo metadata and failed strict verification. That rejected packaging copy is retained only in the private cache. The delivered ZIP was created from the valid local-cache build, copied, re-extracted and checked successfully; no security attributes on user files or installed apps were removed.

### Preservation, files and artifacts

Created **16 files** (11 app files, 3 test files, ADR-019 and implementation report), modified **44**, removed **0**. MASTER_SPEC, all prior ADRs, original entitlements and core FileOperationsService/TransferManager/Hash/Evidence/OCR/PDF/Archive engines remain byte-identical. MVVM + Service Layer and original command ownership remain. The source baseline is retained; no commit/push, reset or repository replacement was performed.

After all apps/runners closed, the three native dialog preference values changed by tests were restored through their actual container preference domain. Original Workspace and preferences bytes/modes and OCR index inventory exactly match pre-test snapshots. The installed `/Applications/CaseFinder.app` executable remains SHA-256 `d0d1d3ccdaf0b4ff6338ae92d52344c9304d2dc04a455b45b9c23adfbe417563`; installed and prior rollback signatures pass. The prior rollback at `~/Library/Application Support/CaseFinder/Install Backups/20261106-114825-before-latest-release/CaseFinder.app` is retained. **This request delivered source/build/tests; the redesigned Release has not replaced the installed application.**

Final evidence: ignored `build/design-implementation-20261107-081825/`, including All-02.xcresult, Release-03.xcresult, summaries, input/source inventories, native screenshots, signature/package/state checks and review patch. Private backups, raw runtime logs and exact Debug images remain under `~/Library/Caches/CaseFinder-Design-20261107-081825/`.

Release delivery: `build/design-implementation-20261107-081825/Products/CaseFinder-Documents-20261107.zip` (SHA-256 `fc4dcba8e9e642f633ee222195ef044aaa77454a4ce4df5eebe9dd37bc8b8bfe`). The matching valid app is in the private cache's `ReleaseDerivedData/Build/Products/Release/CaseFinder.app`; executable SHA-256 `0524a7a921c1a0759eec161f761de693bc5e985e89b646ebd346ef624b73376b`.

**Approved Documents Workspace scope is complete. No further feature phase was started.**

## Approved grouped Settings implementation — completed 2026-11-12

**COMPLETE — Release build and complete current-source regression PASS.** The user approved “Theo nhóm” after reviewing the Settings mockup. This is a scoped Settings extension; Phases 0–16 and Documents Workspace remain. MASTER_SPEC and prior ADRs are preserved. The final results below supersede the interim attempts retained for traceability.

Implemented native grouped sidebar/Form sections, typed app-local preferences, captured defaults for new Workspaces/tabs/transfers and new Hash/Central Search presentation, application appearance, restoration-off retaining the catalog/Evidence/grants, optional persisted per-tab hidden-file visibility, ordinary regular-file copy verification and confirmed private OCR index management. Existing queue concurrency is two workers, correcting the mockup's inaccurate serial description; no concurrency preference or safety bypass was added.

Interim validation history: initial Debug and universal Release builds passed. Units-01 passed **325 functions / 339 executions**, zero failures/skips; its compiler log contains no Swift warning after correcting the new generic preference reader. Additional retained-copy/Evidence/window-selection integration coverage brings the final inventory to **328 unit functions and 63 UI functions**. Focused-01 passed the five Foundation scenarios; new tests required native control/locator/wait corrections. Focused-03 passed verified Copy, real OCR index clear/relaunch and restoration-off; Focused-04 passed all three grouped Settings scenarios after correcting scoped menu selection and native Boolean value handling. Checkbox styling explicitly matches the approved design, and the sidebar keeps “Tìm kiếm & OCR” visible.

Focused-02 was interrupted during a stuck XCTest accessibility-snapshot request before completing its first case. Independent native AX inspection showed both browser panes and a responsive window; process samples retain the runner wait and idle application loop. All-01 and All-02 each passed their 327-function unit stage and the UI cases completed before intentional interruption for two final index-management corrections: visible disabled state during competing work and selecting the validated active-window Workspace instead of a hidden launch placeholder. Only these task-owned fixture sessions were closed normally; system protection/permission/service configuration was unchanged.

All-03 completed both targets: **328 unit functions / 342 executions in 45 suites PASS; 62/63 UI functions PASS, one failure**. The failing multi-window test still located Settings by the logging picker, which now belongs to Diagnostics. Only that locator was corrected to the General category; all functional assertions remain. Production inputs are unchanged from the successful universal Release-05. All-03 reports 26 runtime warning summaries, separate from compiler diagnostics.

On 2026-11-12, Focused-05 was found incomplete after an interrupted session. Focused-06 failed during a native folder-panel interaction with a System Settings window interrupting XCTest; Focused-07 did not finish choosing its fixture folder during another interrupted session. Focused-08 failed before any test executed: the system log records `Writer daemon requires authentication to enable automation mode` followed by `Timed out while enabling automation mode`. The user completed authentication directly. These runs are retained as incomplete/failed evidence, not PASS.

Release-06 **BUILD SUCCEEDED**, universal arm64 + x86_64, strict all-architecture signature PASS, original three entitlements unchanged, zero Swift compiler diagnostics. Units-02 **328 functions / 342 executions in 45 suites PASS**, 26.829 seconds. After authentication, Focused-09 **1/1 multi-window test PASS**, with all menu/window/data assertions retained. The subsequent unfiltered All-04 completed both targets without exclusions and passed every test, including that repaired multi-window case. No production code changed after All-03; only the obsolete test locator changed.

### Final validation

All-04 started **2026-11-12 19:30:40.307 +0700** and finished **20:22:50.785 +0700**, Asia/Ho_Chi_Minh (3,130.478 seconds). The whole shared scheme ran with parallel testing disabled and no target/class/function exclusions. Exact arguments are retained in `final-commands.json`.

| Check | Final result |
| --- | --- |
| Full shared scheme, All-04 | **PASS: 391 unique functions / 405 device executions**, 0 failed/skipped/expected failures |
| Unit target | **328 functions / 342 executions in 45 suites PASS**, 28.490 seconds; all 309 prior functions plus 19 new |
| Native UI target | **63/63 functions PASS**, 3,089.294 seconds; all 58 prior functions plus 5 new |
| UI inventory audit | Actual 63 identifiers exactly match the source inventory across 19 classes; no missing/extra/nonpassing cases |
| Universal Release-06 | **BUILD SUCCEEDED**, arm64 + x86_64; strict deep signature valid on both architectures |
| Entitlements | Original sandbox, app-scoped bookmarks and user-selected read/write only; unchanged |
| Swift compiler diagnostics | **0 warnings/errors** in final Release, unit and full-scheme logs |
| Native visual review | Final General/Light and Operations/Dark screenshots inspected; full sidebar labels and grouped controls legible |
| Frozen code/project inputs | **154/154 unchanged** between final validation and handoff; no new input or source drift |
| Release ZIP | Re-extracted outside the synced project; strict signature PASS and every file/link/mode matches the valid build |

UI coverage by class: Batch Rename **3/3**, Document Tools **3/3**, Documents Workspace **7/7**, Duplicates **2/2**, Evidence **3/3**, File Browser **4/4**, File Operations **5/5**, Search **3/3**, Folder Compare **2/2**, Foundation **5/5**, Hash **2/2**, Multi-Pane **4/4**, Multiple Windows **4/4**, OCR **4/4**, Preview **2/2**, Settings **3/3**, Storage **2/2**, Transfer **2/2**, Workspace **3/3** — all PASS.

New coverage includes preferences/defaults and malformed values, saved/new tab and Workspace isolation, real hidden-file listings, restoration-off retention, selected search-provider admission, real ordinary-copy hashes for all algorithms, retained committed copies on verification failure/cancellation, Evidence authorization and queue settlement, active-window index selection and clear-lease ownership. Native tests exercise all seven Settings groups, app-local Light/Dark appearance, persistence across relaunch, preserved saved presentation, real copy verification and confirmed clearing of a real OCR index while retaining source bytes.

### Warnings and validation limits

All-04 retains **26 runtime QoS warning summaries in 26 UI tests**. The modern result and all 63 legacy UI summaries were reviewed; each warning describes an internal user-interactive thread waiting on Default QoS. Current contexts provide address-only stacks and no application source filename. Raw contexts are retained in the private cache; previous-run symbolication is historical and is not reused as proof of attribution for this run. These warnings remain unresolved observations, separate from compiler diagnostics and test failures. No checker suppression, speculative code workaround or system-security/service change was applied.

App Intents metadata-extraction skip notices occur because the app has no AppIntents dependency; destination-selection and host linkd/sandbox/Vision diagnostics are recorded separately. They are not Swift compiler warnings. Execution was on Apple Silicon, macOS **27.2.1 (26B131)**, Xcode **27.2 (27B52)**. Intel/macOS 14 runtime and notarized public distribution are not claimed. Ordinary verification remains opt-in for regular-file data forks, not verified directory trees; a failed post-commit verification retains its destination. Queue concurrency remains two workers and Copy as Evidence retains SHA-256.

### Files, preservation and delivery

Created **3 files**: `CaseFinder/Services/CopyVerificationService.swift`, `docs/settings.md`, `docs/adr/ADR-020-grouped-settings-and-captured-defaults.md`. Modified **29**, removed **0**. The complete paths and final review patch are in `source-changes-final.json` and `settings-review-final.patch`. Changes cover the existing Settings/MVVM composition, narrowly scoped default/verification integration, five existing test files, project registration, README, architecture and this progress record. MASTER_SPEC, ADR-001–019 and original entitlements are byte-identical. **30/33 existing service files are unchanged**, including the FileOperations/Hash/Evidence/OCR/PDF/Archive engines; SettingsService, FileSystemService and TransferManager have the reviewed integration changes. No dependency was added.

All CaseFinder/test-runner processes ended. The 95 files in the November 12 resume snapshot still match every byte and mode; 66 additional files are confined to the existing disposable `UITests/` and `UnitTestHost/` stores. The actual user-root Workspace archive was absent at the task baseline and remains absent. Two native panel preferences (`NSOSPLastRootDirectory`, `NSWindow Frame GoToSheet`) were restored through the actual container preference domain; all four preference values and mode match the resume snapshot. That snapshot was captured while Focused-06 was starting and is not represented as an exact pre-first-test capture. `/Applications/CaseFinder.app` and the historical rollback path were absent at the current task's baseline; no application was installed or replaced. Earlier installation records above remain historical. No commit/push, repository replacement or unrelated feature was performed.

Source baseline, complete logs/result bundles, restricted snapshots and current raw warning contexts remain in private `~/Library/Caches/CaseFinder-Settings-20261111-130432/`. Reviewed evidence is in ignored `build/settings-20261111-130432/`: final commands/status, All-04 summary/test tree, final-test/source/state reviews, warning review, signatures/package manifests and native screenshots. User-facing behavior is documented in [Settings](docs/settings.md), ownership in [architecture](docs/architecture.md) and [ADR-020](docs/adr/ADR-020-grouped-settings-and-captured-defaults.md).

Release delivery: [CaseFinder-Settings-20261112.zip](build/settings-20261111-130432/Products/CaseFinder-Settings-20261112.zip), SHA-256 `d0c5bf49e61b8fa24b970b8eed2ca4a1dcfe439d83e9e4f7c47d5f01080de118`. Valid app: private cache `ReleaseDerivedData/Build/Products/Release/CaseFinder.app`; executable SHA-256 `a708e8874c5fe045ff816ce105f2b070283e81e943fefad21b7f719f25dddcf8`. Final native screenshots: [General / Light](build/settings-20261111-130432/Screenshots/Settings-General-Light.png), [Operations / Dark](build/settings-20261111-130432/Screenshots/Settings-Operations-Dark.png).

**Approved grouped Settings scope is complete. Phases 0–16 and Documents Workspace are preserved. No further feature phase was started.**

## Installed grouped Settings Release — 2026-11-12

**INSTALLED / ACCEPTANCE PASS.** The user authorized installing the latest Release with “Theo nhóm” Settings, retaining any current installed app for rollback and checking main functions. The target `/Applications/CaseFinder.app` did not exist before installation; no process was running from that path. Accordingly, no prior installed application could be copied into a rollback. Historical releases, caches and backups were retained. The verified Settings Release ZIP and original cache build remain available for reinstalling this version.

Installation completed at **20:47:27 +0700**; final acceptance review completed at **20:58:49 +0700**, Asia/Ho_Chi_Minh. Release-06 was copied from the valid local cache into a separate staging app inside `/Applications`, verified before publication, then renamed to the final target. The installed bundle matches every file/link/mode in the validated Release manifest; its strict deep signature passes on **arm64 and x86_64**. The original three entitlements remain unchanged. Executable SHA-256: `a708e8874c5fe045ff816ce105f2b070283e81e943fefad21b7f719f25dddcf8`.

### Installed application acceptance

These checks used the normal sandboxed `/Applications` Release with native menus, keyboard commands and folder choosers, without Debug UI-test overrides. All operations used five newly created synthetic source files under a dedicated temporary fixture; no personal document was selected.

| Check | Observed result |
| --- | --- |
| Launch and default presentation | **PASS** — two panes, Inspector and File Shelf; installed executable path verified |
| Native grouped Settings | **PASS** — all seven sections open; native menu/shortcut, actual default values and empty OCR index summary reviewed |
| Appearance and persistence | **PASS** — System/Light/Dark work; ordinary-copy verification and SHA-512 persist after confirmed process exit and relaunch |
| Browser and four panes | **PASS** — native fixture-folder grant, listing/double-click, independent Source/Destination/Other paths, active Inspector follows Other.txt |
| File Shelf / Transfer Queue | **PASS** — reviewed Copy creates the actual destination and reports `Completed; copy hash matched`; independent byte comparison passes |
| Hash Inspector | **PASS** — displayed SHA-512 exactly matches independent hashlib calculation for the 85-byte source |
| Quick Look / PDF Inspector | **PASS** — both PDF page texts visible through native Quick Look; Inspector reports two pages |
| Central Search | **PASS** — explicit filename query returns exactly the source and copied Readme.txt from three pane roots |
| PDF export and split | **PASS** — independent PDFKit readback verifies two output pages with unchanged text/order and two split files with one corresponding page each |
| ZIP create, browse and extract | **PASS** — actual listing contains Sample.pdf; independent zipfile CRC/payload checks pass; extracted PDF is byte-identical to source |
| Multiple windows | **PASS** — new window receives the two-pane default; closing it retains the original four-pane window and paths |
| Quit/relaunch | **PASS** — confirmed native Quit removes the installed process; relaunch restores the four-pane session and three paths, with transient queue/Shelf work empty |
| Source preservation | **PASS** — all five original fixture files retain SHA-256, nanosecond modification time and POSIX mode |
| Clean handoff | **PASS** — test session/fixtures archived privately; installed app reopened with one empty default Workspace and “Theo nhóm” Settings visible |

Normal-Release OCR recognition, iCloud/physical external-volume operations and Evidence acquisition were not repeated in this installation smoke test. Their automated coverage remains in the full All-04 result; opening the Settings OCR index manager here is a UI/summary check, not a new OCR recognition claim.

### Data preservation and validation boundaries

Before installation, the actual user-root Workspace archive was absent. The application support tree contained **161 files / 343 total manifest entries** from the existing isolated test stores. Every pre-existing byte/link/mode still matches the private pre-installation snapshot. The two Workspaces created for acceptance contained only this fixture's URLs and no Evidence sources; their generated catalog was moved into the private acceptance archive, retaining the test session rather than deleting it. Synthetic source files and all generated outputs were also moved intact into the private fixture archive. The final first-launch catalog contains one clean Workspace, no fixture path/bookmark and no Evidence source.

The three preference keys created by acceptance (`appearance.mode`, `hash.defaultAlgorithm`, `transfers.verifyRegularCopies`) were removed after restoring their effective defaults. All original preference values and the preference file mode match the pre-installation snapshot again, including native panel values. Final launch uses System appearance, SHA-256, ordinary-copy verification off and the approved two-pane defaults. The installed app remains running with Settings open for the user.

No application source/project input changed: **154/154 match the All-04 frozen manifest**. No new build or full XCTest rerun was needed for this byte-identical installation. The applicable full test result remains **328 unit functions / 342 executions in 45 suites + 63/63 UI functions, 391 unique functions / 405 executions PASS**, zero failed/skipped/expected failures. Installed-Release acceptance is recorded separately and does not relabel manual checks as XCTest results. The earlier **26 runtime QoS warning summaries** remain documented; this installation does not claim their elimination. Local ad-hoc signing and Apple Silicon runtime validation remain distinct from notarized distribution or Intel/macOS 14 runtime acceptance.

Reviewed evidence: ignored `build/settings-install-20261112-204726/` contains `install-checks.json`, frozen inputs and Release manifest, `acceptance-output-checks.json`, `pdf-output-validation.json`, `quit-process-check.json`, `state-restoration.json` and `installed-release-acceptance.json`. Restricted pre-installation state, archived acceptance catalog and synthetic inputs/outputs are retained under `~/Library/Caches/CaseFinder-SettingsInstall-20261112-204726/`. The existing verified delivery ZIP remains `build/settings-20261111-130432/Products/CaseFinder-Settings-20261112.zip`.

**The latest grouped Settings Release is installed and accepted. No later feature scope, source change, commit or push was added.**

## Grouped Settings QoS audit and full rerun — 2026-11-12

**COMPLETE — diagnosis and full current-source regression PASS.** All 26 All-04 warning summaries were extracted and classified against current system/application image identities: **14 Services/Accessibility attribute-count, 10 Services/Accessibility children and two native text-checking/field-editor paths**. All share Foundation NSConditionLock waiting for the AppKit Data Detectors scanner. The archived and separately scoped live logs agree on **40 baseline runtime events** (26 Services/Accessibility, 14 text checking), distinct from the summary count. Full details, exact UUID/offset proof, timestamp-matching limits and source review are in [runtime analysis](docs/qos-runtime-analysis.md#grouped-settings-follow-up--2026-11-12).

The pinned All-04 Debug image resolves application frames only to bootstrap and, in one additional event, the existing FileTableView native focus path. The focus method performs no worker wait. OCRSourceReader/TransferMonitor locks protect bounded state without I/O/suspension; TransferManager.wait uses a checked continuation. **No evidenced application fix was found or applied.** Application source, tests, scheme, entitlements, Services, text checking and the performance checker remain unchanged; no suppression is introduced.

The new full shared scheme uses `All-01.xcresult` in the distinct QoSSettings cache, with both targets, parallel testing disabled and no exclusions. It ran from **2026-11-12 21:31:27.996 through 22:23:58.152 +0700**, Asia/Ho_Chi_Minh (3,150.156 seconds).

| Check | Final result |
| --- | --- |
| Full shared scheme | **PASS: 391 unique functions / 405 device executions**, 0 failed/skipped/expected failures |
| Unit target | **328 functions / 342 executions in 45 suites PASS**, 29.795 seconds |
| Native UI target | **63/63 PASS**, 3,072.967 seconds; exact inventory match across 19 classes, no missing/extra cases |
| Debug/test compiler review | **0 Swift warnings/errors**; host/tool informational notices recorded separately |
| Code/project integrity | **154/154 unchanged**, including tests, scheme and entitlements |
| Rerun runtime warnings | **26 summaries in the same 26 tests**, same 14/10/2 classification; 42 actual events, all on the same verified framework wait |
| Installed Release | Original file/link/mode manifest matches; strict all-architecture signature and original entitlements PASS |
| Actual Workspace/data | **162 original files / 344 manifest entries** retain bytes/link targets/modes; actual user Workspace archive unchanged |
| Preferences/session | Two native panel values restored; all original preference values and file mode match; CaseFinder/runners closed as before the audit |

The new warning log archive and separately scoped live extraction agree on **42 actual events: 27 Services/Accessibility and 15 text checking**. Exact current Debug UUID **DD0CD2FC-E95B-3997-BCE4-86E059E62F12** was used for new application offsets; the old All-04 Debug UUID was not substituted. The same five application symbols resolve to bootstrap or native table focus, with no CaseFinder-owned worker/lock at the wait. All new summary/event leading frames were checked against the recorded Foundation/AppKit UUIDs and offsets. The 26 warnings remain documented observations, not suppressed, fixed or asserted harmless.

Only **PROGRESS.md and docs/qos-runtime-analysis.md** changed. No application-code fix was warranted, so Release was not rebuilt or reinstalled; the user-authorized conditional replacement/rollback step was not needed. The installed executable remains SHA-256 **a708e8874c5fe045ff816ce105f2b070283e81e943fefad21b7f719f25dddcf8**. The original installed bundle and data snapshots are retained privately. All 64 new support files belong to existing isolated test stores; no actual Workspace/Evidence/index payload was removed or overwritten. No system security/service setting or unrelated repository history was changed.

Reviewed evidence: ignored `build/qos-settings-20261112-212351/` contains commands/status, frozen inputs, exact UI inventory, baseline-26-classification.json, baseline-analysis.json, All-01 summary/tree, final-test-review.json, rerun-26-classification.json, rerun-warning-review.json and final-state-review.json. Restricted raw diagnostic archives, live extracts, image metadata, decoded/symbolicated events, original installed/data snapshots and both pinned Debug images remain in `~/Library/Caches/CaseFinder-QoSSettings-20261112-212351/`. No commit, push, new dependency or feature phase was added.

## Main-window refresh, VieFinder identity and localization — 2026-11-19 to 2026-11-25

**IMPLEMENTED; UI regression pending.** Approved in mockups and implemented on branch `ux/declutter-main-window` (merged into `main`), recorded in [ADR-021](docs/adr/ADR-021-main-window-refresh-liquid-glass-and-localization.md). Commits:

| Commit | Scope |
| --- | --- |
| 0b5a23e | Initial import of the Phase 16 tree (first commit of the repository) |
| 247567a | One navigation row per pane, toolbar without duplicate navigation, collapsible drawer, Go › Refresh |
| 2af27f7 | Liquid Glass navigation layer on macOS 26+, standard Inspector column, window subtitle |
| 55f3c57 | Breadcrumb over the path field, Filter Current Folder, Go to Folder, Quick Open |
| 01aec99 | Rename CaseFinder → VieFinder (bundle identifier kept), Icon Composer app icon |
| 6b95ac0, c014b6b | Hit targets, spacing, table column fitting, toolbar view-mode sizing, wrapped sidebar text |
| b6b44f6 | New sidebar (sections, capacity, Eject, policy chip) and English/Vietnamese String Catalog with in-app language choice |

### Validation

| Check | Result |
| --- | --- |
| Clean Debug build-for-testing (every build started from a removed DerivedData folder) | **PASS**, 0 Swift warnings/errors |
| Unit target | **331/331 PASS** (328 previous + 3 new filter/matching tests), scheme language English |
| Native UI target | **NOT RUN** since the 2026-11-12 All-01 regression; tests touching moved controls and Settings text were updated but not executed |
| Visual checks | Window, toolbar, pane rows, table, drawer, sidebar, Settings and menus captured in Debug and installed Release builds; Vietnamese and English launches compared |
| Release | Universal arm64 + x86_64, ad-hoc signature strict-verified, original three entitlements, `en.lproj` and `vi.lproj` |

### Installation and data

Each install replaced `/Applications/VieFinder.app` only after moving the previous bundle to `~/Library/Application Support/CaseFinder/Install Backups/<timestamp>-before-<commit>/`; the original `/Applications/CaseFinder.app` is retained there as `…-before-VieFinder-rename`. The bundle identifier is unchanged, so the existing Workspace archive, grants and Evidence Sources were reused; the installed app restored the user's Workspace and open folders.

On 2026-11-25 the repository moved from `~/Documents/Phan_Mem/VieFinder` (synced by iCloud Drive, which had created 15 conflict copies such as `MainWindow 2.swift`) to `~/Developer/VieFinder`. The conflict copies were older versions already in git and were moved to the Trash. A clean build and the unit target passed at the new location.

### Open items

1. Run the full native UI target and fix any regression.
2. Exercise sidebar Eject with a physical removable volume.
3. Review Vietnamese wording in less common dialogs (archive, PDF, OCR, batch rename).

## Activity Log, Undo and feature removal — 2026-11-25 to 2026-11-30

**Activity Log and verified Undo (commit 2ad8395, on `main`).** Local journal (`activity.json` in the container, 30/90/180/365-day retention), drawer Activity tab, Activity Log window (⌥⌘L) with filters and CSV export, Edit › Undo/Redo (⌘Z/⇧⌘Z) for the 50 most recent operations within 7 days. Each item is checked (device/inode, size, modification date, original name free) before and while undoing; Undo never overwrites, goes through the Evidence and storage-policy guards and is itself recorded so it can be redone. Evidence copies and operations that replaced an item are not undone automatically. Unit target 339/339 at that commit.

**Feature removal (branch `cleanup/remove-rare-features`).** Approved by the user from a reviewed list:
- Removed: PDF Tools, Archive Browser & ZIP (and the embedded libarchive module), OCR and indexed text, Duplicate Finder, Folder Compare, saved searches (Smart Folders), pane tabs, the four-pane layout, Gallery view, MD5/SHA-512, and the Search & OCR, Shortcuts and Diagnostics Settings sections. Logging keeps a fixed Info threshold.
- Search: one in-window Search (⌘F) over the folders open in the Workspace's panes or the active pane's folder. Its metadata walker was kept as `FolderMetadataWalker`.
- Panes: a window has at most two panes; each pane has one folder view.
- Data: Workspace archive format **5**. Earlier files are read and converted: first two panes kept, only the visible tab kept, `quad` opens as Vertical Split, `gallery` as List, saved searches dropped. Earlier app versions refuse format 5 instead of misreading it. The user's own archive had no saved searches, one tab per pane and empty panes 3–4, so nothing was lost; no OCR index existed.
- Localization: 369 strings that are no longer used were removed; new strings translated.
- Validation: clean Debug build; unit target **252/252 PASS** (tests for removed features deleted, migration test added). Screenshots of the main window, Search and Settings in Vietnamese checked. The native UI target was edited to match but **not run**.

**Finder-style icons, column chooser and live iCloud status (2026-12-01).** Real system icons in List, Icons and Columns views (cached; Evidence items badged); optional List columns (Size, Kind, Date Modified, Date Created, Date Added, iCloud) chosen from the header menu or View › Show Columns and stored in `browser.listColumns`; iCloud status shown as badges (cloud-only badge downloads on click); per-pane FSEvents watcher refreshes the listing on direct changes in the folder, coalesced and keeping selection. Unit target **256/256 PASS** after a clean build; screenshots checked on an iCloud-synced Desktop. Clicking a cloud-only badge was not exercised with a real cloud-only file; the UI target was not run.

**Four-pane layout restored (2026-12-01).** At the user's request: Quad Pane (⌘4), the Quick Open command and the Settings option are back. Workspace archive format **6** keeps four panes; format 5 files (two panes) gain two empty panes and centred quad dividers, and format 4 files keep their quad layout. Builds that know only format 5 refuse format 6. Two unit tests that depended on this Mac's New Workspace default layout were made independent of it. Unit target **258/258 PASS** after a clean build; four-pane screenshot checked.

