# ADR-002: Minimal MVVM with a service layer

- Status: Accepted
- Date: 2026-10-16
- Scope: Phase 0 — Foundation

## Context

The specification calls for MVVM plus services, local-first privacy, modern Swift concurrency, and incremental delivery. The repository started empty. A broad Clean Architecture, future domain models, and a framework per folder would add complexity without serving Phase 0.

## Decision

Keep one macOS app target with App, Models, Views, ViewModels, Services, and Utilities folders, plus separate unit-test and UI-test targets under Tests. Use explicit initializer injection from `CaseFinderApp`.

- Views render UI and delegate actions. They do not access preferences or perform filesystem IO.
- Main-actor observable view models hold presentation behavior and mediate services.
- `SettingsService` owns the typed logging preference in app-scoped `UserDefaults`.
- `LoggingService` wraps Apple's local Unified Logging; a small `Logging` protocol permits recording view-model interactions in tests.
- The `LoggingLevel` model is a `Sendable` value type. Swift 6 and complete strict-concurrency checking apply to every target.
- Main-actor services in this phase perform small framework calls only. Future long-running IO requires background/actor isolation designed in its own phase.

Enable App Sandbox and Hardened Runtime now with no additional capability entitlement. This is sufficient for the empty window, app preferences, and local diagnostics. Do not disable sandboxing to anticipate file access; document selected-folder permissions/bookmarks and entitlement tradeoffs when file access is implemented.

Use no third-party dependencies, service locator, persistence database, generic repository layer, or future-feature model/service shells. Future application data belongs in a platform-resolved application container; do not hard-code developer paths. Product display name and logging subsystem derive from bundle metadata.

## Consequences

The foundation is testable without business documents, network access, or source-file IO. Dependency lifetimes are visible at the app entry point. Preferences are small and app-local; they do not establish Workspace persistence or state restoration. Unified Logging provides development diagnostics only, with private interpolated messages and system-controlled retention.

The file access and distribution strategies remain open decisions for later phases. Renaming the bundle identifier may require preference/container migration. Local ad-hoc builds are suitable for development validation and are not public-release artifacts.
