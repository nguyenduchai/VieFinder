# ADR-011 — Application-level Evidence Source protection and explicit verified copies

Date: 2026-10-22  
Status: Accepted for Phase 9

## Context

Folders/volumes marked as Evidence Sources must remain readable while CaseFinder refuses source mutations and incoming writes. Protection must apply across cached panes, Workspaces, windows and relaunch. Existing staged file operations, cloud policy, window-owned permission panels and the Phase 8 streaming hash service already establish the necessary foundations. Phase 10 transfer scheduling is outside this decision.

## Decision

WorkspaceLibrary owns one observable EvidenceProtection and one EvidenceAccessGuard actor. Sources are absolute folder URLs with saved canonical/relocated aliases. UI checks saved paths without filesystem IO; service checks resolve existing prefixes and symlink ancestors off MainActor. Component boundaries avoid ordinary prefix collisions. Conservative case/Unicode folding may protect extra names on case-sensitive filesystems. A destructive operation on an ancestor of a protected root is also refused. Protected-source drags advertise/resolve Copy. Normal Copy, reads, explicit hashes and Quick Look remain available.

Archive v3 adds a required, validated evidenceSources array. The existing single writer migrates v1/v2, retaining their Workspace/window/bookmark data. Older applications reject v3, rather than silently dropping its protection. Malformed or unsupported archives retain the existing fail-closed load behavior. Bookmark relocation adds aliases without removing original paths, including unavailable sources. Removing a Workspace does not remove global protection. Mark/remove share the existing application mutation exclusion gate; failed mark saves retain in-memory protection and expose Retry Save. Failed removal saves restore protection before releasing the gate. Removing protection requires explicit confirmation in the owning window.

EvidenceFileOperationsService checks admission. The existing FileOperationsService accepts a small async authorizer, invoked before mutation, after actual conflict/unique-name resolution and immediately before commit. Its EXCL/SWAP, retained replacement, rollback and cleanup behavior remains intact. Workspace StoragePolicyService still wraps these operations. No chmod, ACL, volume flags, new entitlement, filesystem monitor or custom forensic filesystem layer is introduced.

EvidenceCopyService composes existing FileOperationsProviding and HashProviding actors. Each explicitly selected regular local file is SHA-256 hashed, copied through the existing engine and then hashed at the actual committed destination (including Keep Both). Source entry identity/size/nanosecond timestamps are compared across stages; the destination is checked around verification. A successful historical result requires valid SHA-256 values, equal digests/byte counts, unchanged observed entries and no cancellation. Folders/packages/links/special files receive no verified-tree claim. Conflicts remain owner-bound and support the existing decisions. Multiple selected files execute sequentially within one user command; there is no persistent task queue or scheduler.

A committed destination survives verification failure or cancellation and is explicitly labeled unverified. Completed records include failed/skipped/cancelled outcomes. Hash stages show real hash byte progress; Foundation's synchronous copy stage is indeterminate and cancellation is cooperative at safe checkpoints. Quit/layout/pending-dialog guards continue using the existing mutation session. Results stay transient in their originating pane and describe their recorded time, not future integrity.

VerificationReportService renders all required fields in TXT/CSV, including unavailable values, actual/requested destination, commit state and failure reason. TXT escapes control characters; CSV quotes fields and neutralizes formula-leading values. A window-owned NSSavePanel obtains explicit destination access with directory creation disabled. Evidence and Workspace cloud-policy guards authorize report writes. Foundation supplies an owned itemReplacementDirectory on the target volume, with a mode-0600 payload preceding atomic replacement. A Save-panel file grant does not authorize an arbitrary sibling staging directory. No report is written automatically or given a legal evidentiary claim.

## Consequences and limits

This protects operations issued through CaseFinder. External applications, native system panels, concurrent external filesystem changes, force quit, hard-link aliases elsewhere and underlying filesystem behavior are outside an immutable-source guarantee. Path/entry checks are race detection, not locked snapshots, tamper-proof audit or a hardware write blocker. Unknown custom sync roots retain the existing cloud-classification limitation. Sources may be overprotected after relocation until explicitly removed. Marking a root does not disable CaseFinder's own private settings/log/archive persistence.

No third-party dependency, new permission, recursive directory verification, metadata editor, PDF report, transfer queue, pause/resume, scheduler, OCR, search or Phase 10 work is added. Runtime validation and exact limits belong in PROGRESS.md.

Explicit iCloud download/hydration requests into protected sources are also refused; existing metadata polling remains read-only. Hydrate cloud files before marking a source when a local copy is needed. Filesystem/provider side effects of ordinary reads are outside app-level write-blocking guarantees.
