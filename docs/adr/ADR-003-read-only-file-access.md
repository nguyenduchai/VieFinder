# ADR-003: Read-only file browsing within App Sandbox

- Status: Accepted
- Date: 2026-10-16
- Scope: Phase 1 — File Browser Core

## Context

Phase 1 needs real folder enumeration, Desktop/Documents/Downloads navigation, and opening files in their default application. Phase 0 deliberately granted no file-access capability. Filesystem mutation and session/Workspace restoration remain outside this phase.

## Decision

Retain App Sandbox and add only `com.apple.security.files.user-selected.read-only`. Use the public AppKit `NSOpenPanel` for selecting one directory, with folder creation disabled. This is a narrow AppKit integration for the system permission boundary; the SwiftUI App lifecycle and single-window architecture are unchanged.

The system starts scoped access for an accepted open-panel URL. `FolderAccessService` retains the original scoped URLs for the session and balances them with `stopAccessingSecurityScopedResource()` when released. Keeping session grants permits Back/Forward navigation to previously selected roots. Access outside a selected folder is still enforced by macOS; a path-prefix check only decides whether to show a chooser for a sidebar shortcut and is not an authorization mechanism. A cancelled panel leaves the browser untouched.

Bookmarks and grant restoration across app launches are deferred until session persistence is requested. Users choose folders again after relaunch. No app-scoped bookmark entitlement, broad filesystem, read/write, network, iCloud, or Downloads entitlement is added. See [Apple's sandbox file-access documentation](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox).

Desktop/Documents/Downloads are location hints relative to the real account home from public POSIX `getpwuid_r`. Foundation's sandbox-relative home is unsuitable for these hints. The hints grant no permission. First access uses the system chooser, and the browser navigates to the URL actually selected, including when the person chooses a different directory.

`FileSystemProviding` exposes only asynchronous `contents(of:)`. Its concrete actor performs shallow enumeration, lightweight metadata retrieval, natural name sorting, and cancellation checks away from MainActor. Hidden entries are omitted. No recursive scanning, file-content reads, directory-size calculation, or write operation is performed. Missing metadata is displayed as unavailable rather than fabricated. Packages and symbolic links are not descended into as directories.

`FileBrowserViewModel` commits folder contents, path, selection, and history together only after a successful listing. Failed, cancelled, and superseded loads cannot consume history or replace a newer result. Existing content remains available after an error. Views do not use FileManager.

File double-click and Open dispatch to `NSWorkspace.open`; folders navigate inside the app. Packages/symbolic links are handed to the default application. Launch rejection appears as a localized error. Opening a file in another application gives that application its normal behavior; this app does not promise that an external editor is read-only.

## Consequences

The browser can read user-selected locations without disabling sandboxing or implementing Phase 2 operations. Protected/inaccessible locations can still fail due to TCC, POSIX/ACL permissions, missing volumes, or revoked grants. Errors explain the problem and offer folder selection again. No Full Disk Access request or system configuration change is made.

Tests create disposable synthetic directories. Unit tests verify shallow metadata, unchanged file bytes/modification dates, 10,000 entries, history transactions, cancellation/races, and opening-service dispatch. Native UI tests obtain real folder grants via NSOpenPanel, navigate folders/paths, use Back/Forward, cancel a sidebar permission panel, and dispatch a synthetic text file to its actual default application. No unrelated application is terminated.
