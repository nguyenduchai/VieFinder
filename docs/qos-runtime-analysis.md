# Runtime QoS investigation — 2026-11-07

## Finding and decision

The 19 runtime priority-inversion warnings in the final-source UI52-01 result have a common blocking path while AppKit acquires its Data Detectors scanner. Seventeen captured warnings originate from native Services menu population; two originate from native text checking. No CaseFinder-owned wait, worker, lock or service operation appears in those paths. The application frames present at the bottom of the stacks are SwiftUI application entry points.

The evidence supports a framework-owned wait observed in the CaseFinder process on macOS 27.2 (26B123), with Xcode 27.2 (27B52). It does not establish that every macOS version has the same behavior, or that the warnings are harmless. No application-code workaround is justified by these stacks. The runtime checker, native Services menu, text fields and task priorities remain unchanged.

Apple recommends inspecting the backtrace when the Thread Performance Checker reports a priority inversion: higher-priority work can wait for lower-priority work through blocking synchronization. The warning identifies a performance problem to investigate; it does not by itself identify which application or framework owns the blocking primitive. See [Diagnosing performance issues early](https://developer.apple.com/documentation/xcode/diagnosing-performance-issues-early) and [Improving app responsiveness](https://developer.apple.com/documentation/xcode/improving-app-responsiveness).

## Evidence and method

The baseline is UI52-01, which finished on 2026-11-06 with all 52 native UI test functions passing on the final source after the `/private/tmp` fix. All 139 code/project inputs still match that source at the start of this investigation.

The modern xcresult summary lists the warnings with `<unknown>:0`. The legacy `ActionTestSummary.warningSummaries[].sourceCodeContext.callStack` contains the full recorded call stacks. All 19 summaries were extracted and classified individually. Exported test diagnostics also contain 29 actual runtime events; repeated events within a test explain why the event count exceeds the 19 warning summaries. Those events divide into 22 Services-menu and seven text-checking paths.

Symbolication matched each recorded image UUID and image-relative offset against the loaded system framework and the exact CaseFinder debug image. System addresses were rebased to the matching image before using `atos`; directly reusing old absolute addresses with a different process's ASLR mapping was rejected. The CaseFinder debug-image UUID is `36A85000-2391-387C-9C97-45481018B4E3`. Its recorded offsets resolve to `CaseFinderApp.$main` and the debug executable entry point. Private framework symbols are diagnostic evidence only; no private API was added to or called by CaseFinder.

All 19 summaries include this wait:

```text
Foundation: -[NSConditionLock lockWhenCondition:beforeDate:]
AppKit:     _getDataDetectorsScanner
```

The stock Services path then includes `_NSMenuContext` Data Detectors filtering and `_NSServicesMenuUpdater`. Thirteen summaries contain `NSMenu(Accessibility) _openForInspection:` while XCTest inspects the menu hierarchy; four reach Services population through native event/key processing. The text-checking path contains `NSSpellChecker`, `NSTextCheckingController`, field-editor command handling and first-responder changes. Neither path includes a CaseFinder business method.

## Classification of every baseline warning

| UI test | Captured path | Frames |
| --- | --- | ---: |
| BatchRename / PreviewApplyUndoInvalidationAndRelaunchInDarkMode | Services / accessibility inspection | 52 |
| BatchRename / PreviewApplyUndoInvalidationAndRelaunchInLightMode | Services / accessibility inspection | 52 |
| DocumentTools / EvidenceInputsRemainReadableAndProtectedOutputIsRefused | Services / accessibility inspection | 52 |
| DocumentTools / PDFPlanAndArchiveRoundTripInDarkMode | Services / accessibility inspection | 52 |
| DocumentTools / PDFPlanAndArchiveRoundTripInLightMode | Services / accessibility inspection | 52 |
| FileBrowser / PathNavigationEmptyFolderAndFailure | Services / accessibility inspection | 52 |
| FileOperations / NewFolderRenameDuplicateAndTrash | Services / accessibility inspection | 52 |
| FileSearch / WorkspaceFolderFiltersSavedQueriesRelaunchAndOriginRevealInDarkMode | Services / accessibility inspection | 52 |
| FileSearch / WorkspaceFolderFiltersSavedQueriesRelaunchAndOriginRevealInLightMode | Services / accessibility inspection | 52 |
| MultiPane / CrossPaneCutPasteAndKeyboardFocus | Services / event handling | 68 |
| MultiPane / FourIndependentBrowsersAndActiveMenuCommands | Services / event handling | 68 |
| MultiPane / MouseMoveAndOptionCopyBetweenPanesWithConflicts | Services / event handling | 68 |
| MultipleWindow / BackgroundWindowConflictProtectsQuitAndRemainsOwnedByDestination | Services / accessibility inspection | 52 |
| MultipleWindow / NewWindowRoutesMenusAndSettingsToTheCorrectWindow | Services / accessibility inspection | 52 |
| MultipleWindow / OpenWorkspaceInWindowRaisesExistingAndCloseKeepsOtherWindowAlive | Services / accessibility inspection | 52 |
| MultipleWindow / QuitRelaunchRestoresTwoWindowFramesPathsLayoutsAndActivePanes | Services / accessibility inspection | 52 |
| Workspace / CreateRenameSwitchPolicyAndDeleteKeepsDocuments | Text checking / field editor | 75 |
| Workspace / QuitAndRelaunchRestoresFourPathsActivePaneAndDividerProportions | Services / event handling | 68 |
| Workspace / UnavailableSavedFolderRemainsVisibleAndCanChooseFolderAgain | Text checking / field editor | 75 |

Rows abbreviate the test class by omitting `UITests`, and the method by omitting `test` and `()`. The private machine-readable classification retains exact identifiers and complete frames.

## Application source review

- `OCRSourceReader` uses a short `NSLock` critical section only to read or set its read-failure flag. The critical section contains no file read, framework call or suspension.
- `TransferMonitor` protects bounded progress/cancellation state with `NSLock`. Its protected operations do not perform I/O or await another task.
- `TransferManager` waits cooperatively with `Task.sleep`; it does not synchronously block the main thread on transfer work.
- The source contains no `DispatchSemaphore`, `DispatchGroup.wait`, synchronous dispatch-queue wait or application `NSCondition` corresponding to the reported stack.
- The application delegate's native modal Quit confirmations and the file table's in-memory context-menu construction were reviewed. Neither appears in the 19 captured blocking paths. CaseFinder does not replace or implement the system Services submenu.

Changing all worker priorities, removing Services, disabling the checker or changing text-field behavior would obscure or alter the reported behavior without repairing an evidenced CaseFinder defect. None of those changes was made. Production source, tests, scheme and entitlements remain unchanged.

## Independent control and limits

A private, separately identified stock SwiftUI control application was built without CaseFinder code or data access. Its XCTest run failed before any test executed, with `Timed out while enabling automation mode`. A subsequent native inspection confirmed that its window and Services menu opened, but that is not a checker-controlled reproduction. The independent reproduction remains inconclusive.

New complete-suite execution is tracked in [PROGRESS.md](../PROGRESS.md). Initial attempts encountered XCTest configuration/IDE-session transport waits before UI tests started. These initialization failures are separate from the 19 captured QoS warnings. No warning-free runtime, independent minimal reproduction, or newly completed full regression is inferred from the prior passing run.

## Evidence retention

Private raw stacks, unified logs, xcresults, accessibility artifacts and state backups remain in the restricted local cache:

`~/Library/Caches/CaseFinder-QoS-20261107-053303/`

The complete baseline classification is in `all-baseline-warning-contexts.json`, `baseline-19-stack-signatures.json` and `baseline-19-classification.json`. Corrected symbols are in `mapped-runtime-stack.json` and `mapped-runtime-symbols.txt`. The earlier absolute-address symbolication attempt was rejected and is not used for the finding.

Ignored `build/qos-20261107-053303/` contains reviewed summaries and source-integrity evidence. Raw accessibility captures and actual user-state backups are not copied into source documentation.


## Follow-up after the approved Documents UI — 2026-11-07

The redesigned application's final All-02 full scheme passed 309 unit functions (321 executions) and all 58 UI functions. This is a new source revision, distinct from the unchanged baseline investigation above. No checker or system-service workaround was applied.

The result has **24 warning summaries**, with the same two leading recorded framework frames. Scoped live unified logs for the exact UI interval (13:25:33 through 14:12:24 +0700) contain **42 actual runtime events**. All 42 include Foundation UUID `3F6D1ACE-7756-3B52-A297-8E7ADA36194F` at offset 232344 and AppKit UUID `77E3ADB8-E4E8-3912-8599-D43182877C10` at offset 2663724: the same verified NSConditionLock / Data Detectors scanner wait. Duplicate events explain the summary/event count difference. No event in that captured interval lacks this pair.

The exact final Debug image was pinned before further builds: UUID `3BED371A-45B7-3D95-B0AD-1950F59E72F1`. Image-relative application offsets were symbolicated against that image, without reusing old absolute application addresses. Most events contain only CaseFinderApp bootstrap symbols. One also contains the unchanged FileTableView.Coordinator.focusIfRequested, FileOperationTable.viewDidMoveToWindow and its Objective-C thunk: native makeFirstResponder enters the framework path. No CaseFinder-owned worker/lock is present in the captured wait. This is evidence of the framework wait reached by normal native menu/text/focus handling, not a claim that the warnings were eliminated or are harmless. Native focus, Services, text checking and performance diagnostics remain enabled.

Current reviewed evidence is in ignored `build/design-implementation-20261107-081825/runtime-review-final.json`, `final-ui-inventory-check.json` and All-02 summary; raw event/stack data and pinned Debug images are in the corresponding restricted CaseFinder-Design cache. The separate earlier host-XCTest blocker recovered during this implementation; the final full scheme completed without exclusions.

## Grouped Settings follow-up — 2026-11-12

The Settings All-04 baseline passed all 328 unit functions and 63 UI functions before installation. It retained **26 QoS warning summaries**. This follow-up analyzes those current records, rather than reusing the earlier revision's absolute addresses or attribution. The requested new full regression subsequently completed as QoSSettings All-01: **328 unit functions and 63/63 UI functions PASS**, 391 unique functions / 405 executions, zero failures/skips/expected failures. Diagnosis and the new run are recorded separately below and in PROGRESS.md.

### Current diagnosis

All **26/26 warning summaries** have the same captured blocking path:

```text
Foundation: -[NSConditionLock lockWhenCondition:beforeDate:]
AppKit:     _getDataDetectorsScanner
```

| Current All-04 summary path | Summaries | Distinguishing native frames |
| --- | ---: | --- |
| Services / Accessibility attribute count | 14 | NSMenu _openForInspection and _accessibilityArrayAttributeCount |
| Services / Accessibility children | 10 | NSMenu _openForInspection and _accessibilityChildren |
| Text checking / field editor | 2 | NSSpellChecker, NSTextCheckingController and first-responder changes |
| **Total** | **26** | All include the same Foundation/AppKit wait |

The first two categories are native Services population during Accessibility inspection. The longer children stack also contains the normal event loop; that does not make it a separate direct-key-event Services category. Current symbols, rather than stack length alone, determine this classification.

The complete per-test classification is retained in the ignored baseline-26-classification.json. The exported All-04 diagnostic log archive and separately scoped live unified-log extraction contain **40 identical runtime events**: 26 Services/Accessibility and 14 text-checking events. All 40 have the same verified leading wait. These event counts and xcresult summary counts are distinct, without a claimed one-to-one mapping. Some warning-report timestamps have no sufficiently close event; a unique temporal pairing is not established and nearest-timestamp-only attribution was rejected. Classification verifies the complete available nonzero known-system frame signature against exact-run UUID/offset payloads, with ambiguity recorded when multiple events share a signature.

### Image identity and symbolication

The current runtime payload identifies Foundation UUID **3F6D1ACE-7756-3B52-A297-8E7ADA36194F**, offset **232344**, and AppKit UUID **84D3429A-075D-366D-95D1-36B2D44E8B5D**, offset **2663724**. A small separate diagnostic helper reads public Mach-O image metadata; UUID matches are required before symbolication. System images use their arm64e slice and image-relative offsets with atos. The AppKit UUID differs from the November 7 record, so the previous AppKit image is not used as current proof.

The exact All-04 application Debug image was pinned before further builds: UUID **6057EDD1-1AFF-37D9-9AA2-AF0F01F09DCE**. The 40 event payloads contain only these five distinct resolved CaseFinder symbols:

- CaseFinderApp.$main and the Debug executable entry point.
- FileTableView.Coordinator.focusIfRequested, FileOperationTable.viewDidMoveToWindow and its Objective-C thunk, in one additional text-checking event.

The extra event reaches native text checking through the existing public makeFirstResponder call. That code handles a new focus request once, checks active-pane/operation/sheet admission and performs no worker wait. The captured blocking primitive and Data Detectors acquisition belong to Foundation/AppKit. No CaseFinder-owned worker, lock or service method appears at the wait. Every recorded image UUID was identified; four distinct lower AppKit addresses lack named symbols, while their module identity and all relevant blocking/application frames are resolved. This is not represented as complete function-name symbolication of every frame or a proof of harmlessness on every macOS version.

The remaining automation image was identified through the system dyld image UUID catalog as XCTAutomationSupport, UUID FABF5936-4A92-3270-A770-26F925048AF8. Its resolved frames include accessibility hierarchy/attribute retrieval and snapshot requests, confirming the test-inspection route for the Services categories. The recorded dyld UUID was independently checked against its arm64e Mach-O slice. These private framework names are diagnostic evidence only; no private API or framework dependency was introduced into CaseFinder.

### Source review and decision

The current source was inspected in addition to the runtime evidence. OCRSourceReader holds NSLock only around its Boolean failure flag; reads and validation are outside that critical section. TransferMonitor's lock protects bounded progress/cancellation values without I/O or suspension. The current TransferManager.wait uses a checked continuation and cancellation handler; its progress sampler uses yielding Task.sleep. Neither synchronously blocks a thread waiting for a transfer. No application DispatchSemaphore, DispatchGroup.wait, synchronous dispatch wait or NSCondition corresponds to the reported path. New Settings index and copy-verification integrations compose async service calls, without adding a blocking primitive.

**No causal application defect or warranted production fix was found for these 26 warnings.** Production code, tests, scheme, entitlements, native focus, text checking, Services and diagnostics remain unchanged. Removing native functionality or raising every worker priority would change behavior without repairing an evidenced CaseFinder-owned wait. No suppression file or checker-disabling change is introduced. The installed Release remains the previously accepted build unless a subsequent verified source fix becomes necessary.

Apple's [Thread Performance Checker guidance](https://developer.apple.com/documentation/xcode/diagnosing-performance-issues-early) calls for inspecting the backtrace and avoiding synchronous waits across QoS levels. Its [responsiveness guidance](https://developer.apple.com/documentation/xcode/improving-app-responsiveness) distinguishes a busy main thread from one blocked on a resource. Those general recommendations support the method; the ownership finding above comes from this run's captured stacks and source review.

### Current evidence

Reviewed records are under ignored build/qos-settings-20261112-212351/. Private pre-run application/data snapshots, original warning contexts, exported diagnostic archives, scoped raw events, image metadata, decoded UUID/offset payloads, relevant symbols and pinned Debug apps remain under ~/Library/Caches/CaseFinder-QoSSettings-20261112-212351/. The full regression uses its own All-01 result bundle in that new cache, distinct from earlier bundles with the same short name. Final-test, warning and state reviews are complete.

### Complete rerun and preservation

QoSSettings All-01 ran the whole shared scheme without exclusions, with parallel testing disabled, from **2026-11-12 21:31:27.996 through 22:23:58.152 +0700**, Asia/Ho_Chi_Minh. All 328 unit functions (342 executions, 45 suites, 29.795 seconds) and all 63 native UI functions (3,072.967 seconds) passed. The actual UI identifiers exactly match the source inventory across 19 classes. The combined result is **391 unique functions / 405 executions PASS** with zero failed, skipped or expected failures. There are zero Swift compiler warnings/errors; informational host/tool notices remain separate.

| Observation | Settings All-04 baseline | QoSSettings All-01 rerun |
| --- | ---: | ---: |
| Runtime warning summaries | 26 | 26 |
| Services / AX attribute-count summaries | 14 | 14 |
| Services / AX children summaries | 10 | 10 |
| Text-checking summaries | 2 | 2 |
| Actual runtime events | 40 | 42 |
| Services / Accessibility events | 26 | 27 |
| Text-checking events | 14 | 15 |
| Source-owned blocking path found | None | None |

The rerun's warning test identifiers are identical to the baseline's. Its exported diagnostic log archive and separately scoped live logs agree on all 42 events. Each new warning and event has the same verified Foundation/AppKit wait. The new exact Debug image was separately pinned, UUID **DD0CD2FC-E95B-3997-BCE4-86E059E62F12**; it resolves the same five distinct application symbols as the baseline. System frame identities/offsets were checked again, without substituting the baseline Debug image. No new application blocking path was found. The warnings remain observed performance risks, not eliminated warnings or proof that every interaction meets a responsiveness threshold.

All **154 code/project inputs** remain byte-identical to the accepted Settings source, including tests, scheme and entitlements. Only PROGRESS.md and this analysis document changed. Since no application fix was warranted or made, Release was not rebuilt or reinstalled. The installed /Applications/CaseFinder.app still matches every original file/link/mode and passes strict signature verification on both architectures, with original entitlements. Executable SHA-256 remains a708e8874c5fe045ff816ce105f2b070283e81e943fefad21b7f719f25dddcf8.

All **162 pre-existing support files / 344 manifest entries**, including the actual user Workspace archive and pre-existing indexes, retain their bytes/link targets/modes. The 64 new files are confined to the existing disposable UITests/UnitTestHost stores. Two transient native panel preferences were restored through the actual container preference domain; every original preference value and the file mode match the pre-run snapshot. CaseFinder and its test runners are closed, matching the pre-run application state. No system security, service configuration, native text checking or checker settings were changed. Original app/data snapshots remain private; final evidence includes baseline-26-classification.json, baseline-analysis.json, final-test-review.json, rerun-26-classification.json, rerun-warning-review.json and final-state-review.json.
