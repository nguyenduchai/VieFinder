# ADR-009: System Quick Look and selected-item Inspector

- Status: Accepted for Phase 7
- Date: 2026-10-22
- Extends ADR-001–008. Preserves file operations, scoped access and window ownership.

## Context

Phase 7 adds Space Quick Look and a right-side Inspector with filesystem, image, video/audio and PDF metadata. Selection and scrolling must remain responsive. Workspaces and windows already have explicit ownership and one archive writer. Deep metadata must not be collected for every listed file or trigger implicit iCloud downloads.

## Decision

Use the public QuickLookUI `QLPreviewPanel`, with no custom preview renderer. BrowserWindowController accepts panel control through the native responder chain, supplies a window-owned QuickLookController data source/delegate on begin, and releases it on end. Only the current controller updates the application-wide panel. A stable list of selected URLs follows the owner's active pane and Workspace; invalid/empty selection, unmount and pending interactions dismiss the preview. Window focus transfers ownership through the system. Space is handled only by the native file table; path editors keep normal text input. File/context menus expose Quick Look. System Escape/Space dismiss and unhandled arrow keys return to the source table. The system supports selected-item navigation and format-specific preview behavior.

QuickLookUI's legacy Objective-C protocols/NSObject hooks lack complete actor annotations in the SDK. Keep this bridge MainActor-isolated, use narrow `@preconcurrency` protocol conformances and `MainActor.assumeIsolated` inside the three legacy hooks; AppKit invokes them on its UI thread. Do not relax project-wide Swift 6 checking or move UI work to background executors.

Each WorkspaceViewModel owns an InspectorViewModel; the right-side SwiftUI Inspector observes only its active pane's selection. Native View → Show Inspector / Command-I and a toolbar toggle control visibility. Store visibility on Workspace, matching the specification. Decode the new optional Boolean as false for existing v1/v2 archives, retain every existing required field and malformed/future-data protection, and save through the same single writer. No archive version or entitlement change. File selection and metadata remain transient.

MetadataService is an actor with a Sendable protocol/value result. Show listed General fields immediately; debounce deep reads for 120 ms, cancel structured view tasks on selection/pane/Workspace/visibility changes, and reject stale completions even if a provider ignores cancellation. Read fresh filesystem/volume attributes for just one selected entry. No recursive sizes, folder traversal, automatic hashes, thumbnails or whole-file Data allocation. Directories and symbolic links receive only General/File System sections. Multiple selection shows its count without aggregate enumeration.

Read image properties with ImageIO, disabling decoded-image caching and requesting no rendered pixels. Show dimensions/format and a bounded set of EXIF, camera and GPS fields only when present. Use AVFoundation asynchronous asset/track property loads for duration, transformed dimensions, codec identifier, nominal FPS, estimated bitrate and audio sample rate; disallow external media references and cancel pending loads. Use Core Graphics PDF metadata for page count/version, without rendering pages; locked documents explicitly report unavailable page count. Unknown metadata remains unavailable, corrupt content keeps useful filesystem information with a visible notice, and missing/inaccessible entries show a recoverable read error.

Automatic inspection reads content metadata only when public ubiquitous status establishes a local copy. Quick Look rejects known cloud-only/downloading/uploading/unknown/error selections with an explicit Download from iCloud recovery message; it does not silently omit selected cloud files. Uploading alone does not establish local download availability; wait for a confirmed local status before preview, even if the provider may already have local content. macOS still controls provider and Quick Look behavior, so this is no guarantee against a provider independently downloading content or an externally changed file. Existing scoped folder grants authorize reads; no broad access, cloud/network entitlement, backend or dependency is added.

## Consequences

Native Light/Dark, menus, accessibility text selection and standard preview behavior remain. Inspector visibility can increase the minimum window width by 280 points to retain usable file panes. The panel's format support depends on macOS and installed Quick Look providers. Opening a document from system Quick Look uses that application's normal behavior; CaseFinder makes no forensic write-blocking claim.

Synchronous ImageIO/Core Graphics metadata parsing runs off MainActor but may finish its current framework call before cancellation. AVFoundation cancellation is cooperative. Parsing an unusually complex/remote-backed file can delay its own or a later metadata result; stale results cannot replace current selection. No content cache, index, metadata export/editor, hash, Evidence Mode, transfer queue, OCR or search is introduced. Precise test/native Release evidence and unperformed platform/provider checks belong in PROGRESS.md.

Public API references: [QLPreviewPanel ownership](https://developer.apple.com/documentation/quicklookui/qlpreviewpanel), [unhandled preview events](https://developer.apple.com/documentation/quicklookui/qlpreviewpaneldelegate), [ImageIO properties](https://developer.apple.com/documentation/imageio/cgimagesourcecopypropertiesatindex(_:_:_:)), [image cache option](https://developer.apple.com/documentation/imageio/kcgimagesourceshouldcache), [asynchronous media properties](https://developer.apple.com/documentation/avfoundation/avassettrack), [Core Graphics PDF documents](https://developer.apple.com/documentation/coregraphics/cgpdfdocument).
