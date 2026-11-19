# ADR-001: SwiftUI lifecycle and selective AppKit integration

- Status: Accepted
- Date: 2026-10-16
- Scope: Phase 0 — Foundation

## Context

The product requires a native macOS interface with standard menus, keyboard behavior, accessibility, and automatic Light/Dark appearance. The foundation must launch without introducing file-browser or multi-window features from later phases.

## Decision

Use SwiftUI's `App` lifecycle, a single `Window` scene for `MainWindow`, and the native `Settings` scene. Use Apple's standard controls, system semantic styles, and scene commands. Preserve platform-generated application, editing, and window behavior; add only Show Main Window (`⌘0`) to bring the existing scene forward without duplicates.

Retain [Apple's native primary Window lifecycle](https://developer.apple.com/documentation/swiftui/window): closing the last window quits the app. Launching again presents the window. No AppKit lifecycle override is necessary for this foundation.

The deployment target is macOS 14.0, allowing Swift Observation without a compatibility implementation. Phase 0 needs no AppKit bridge or custom window delegate. Add narrowly scoped AppKit integration only when an authorized feature demonstrates a concrete native behavior or performance need, and use public APIs.

Do not precreate Sidebar, FilePane, Inspector, Quick Look, additional windows, or disabled future-feature commands.

## Consequences

The app has a small native scene hierarchy, system settings and menu behavior, and semantic appearance support. There is no Electron, embedded browser, custom rendering framework, or third-party UI dependency. Supporting older macOS versions or changing the lifecycle requires an explicit revision of this decision. Multiple-window behavior remains Phase 5 work.
