# ADR-010: Explicit, cancellable streaming hashes

- Status: Accepted for Phase 8
- Date: 2026-10-22
- Extends ADR-002/003/006/009; preserves window ownership, grants and mutation safety.

## Context

Phase 8 requires SHA-256, SHA-512, MD5 compatibility, bounded-memory reading, cancellation and copying a hash. Selection must not automatically read entire files. Source files may be large, inaccessible, replaced, changed or removed while reading. Evidence Mode and source/destination verification belong to Phase 9.

## Decision

Use Apple's CryptoKit incremental HashFunction implementations: SHA256 by default, optional SHA512 and Insecure.MD5 with a visible compatibility-only explanation. Calculate one explicitly selected algorithm for one regular file from Inspector. Do not automatically hash on selection, preview, listing or startup. No dependency, preference, archive field, entitlement or change to the mutation engine is necessary.

HashService is an actor behind a Sendable HashProviding protocol. Each invocation owns its descriptor, digest and counters. Read at most 1 MiB per iteration in an autorelease pool; never allocate whole-file Data or retain prior chunks. Work runs outside MainActor. Await a Sendable progress callback initially, at most every 100 ms during reading, and on completion, using actual bytes read and the opened file's size. Check task cancellation before opening, between chunks and before publishing. A synchronous kernel read may finish before cancellation is observed; no unsafe forced close or claim of instant network-volume cancellation.

Read fresh public iCloud metadata before opening. Known cloud-only, downloading, uploading, unknown and error states require an explicit existing Download from iCloud action and confirmed local availability. macOS/providers retain control; this check cannot prevent a provider's own concurrent changes or materialization. Existing folder grants remain the read boundary.

Use public Darwin read-only open with O_NOFOLLOW, O_NONBLOCK and O_CLOEXEC. Reject directories, final-component symbolic links and special entries using lstat/fstat; O_NONBLOCK prevents a substituted FIFO from hanging the open. Compare device/inode/size/nanosecond mtime/ctime before opening, after opening, periodically and after the read/final progress callback. Reject growth, truncation, replacement or observed edits and retain no partial digest. Always close the owned descriptor. Parent symlinks and OS-granted paths retain normal filesystem semantics; this is not a path-containment or forensic snapshot mechanism.

HashInspectorView owns a transient MainActor observable HashViewModel. A structured task exists only for an explicit request. Changing the selected FileItem, active pane, Workspace or Inspector visibility destroys/cancels that request; Cancel changes its identity and clears results. Request IDs also reject a provider that ignores task cancellation. Other windows own independent hash state. Read-only hashing adds no mutation admission lock, persistent queue or Quit blocker. A source edited after completion can invalidate its displayed digest; show its calculation time and ask the person to recalculate after changes. Copy Hash explicitly writes only the displayed lowercase hexadecimal value to the native pasteboard. Copying does not read the clipboard or mutate a source.

## Consequences

Memory scales with active requests and a bounded chunk per request, not file length. Several windows can each run an explicit read; no app-wide scheduler/queue is introduced. Cancel does not publish an incomplete digest. Standard semantic SwiftUI controls, progress, selectable values and accessible labels retain Light/Dark and keyboard behavior.

Entry checks detect ordinary concurrent edits but do not lock out external writers or provide an immutable snapshot. Filesystems/providers may have weaker timestamp semantics; a hash describes the bytes read at that time. No VERIFIED badge, compare, Copy as Evidence, verification report, Evidence Source protection, transfer queue, search or OCR is implemented. No legal integrity/audit claim or forensic write-blocking claim. Benchmarks and actual native/Release validation limits belong in PROGRESS.md.

Public references: [CryptoKit SHA256](https://developer.apple.com/documentation/cryptokit/sha256), [incremental updates](https://developer.apple.com/documentation/cryptokit/hashfunction/update(data:)), [compatibility MD5](https://developer.apple.com/documentation/cryptokit/insecure/md5). POSIX open/lstat/fstat semantics are documented in the macOS SDK's public headers and manual pages.
