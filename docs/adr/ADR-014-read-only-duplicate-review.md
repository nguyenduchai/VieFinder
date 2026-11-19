# ADR-014 — Explicit, read-only duplicate detection and review

Date: 2026-10-30  
Status: Accepted for Phase 12  
Extends ADR-002/007/008/010/013. Preserves mutation, Evidence, transfer and comparison behavior.

## Decision

Add Sendable DuplicateScan/group/review/progress values, DuplicateFinding, a DuplicateFinderService actor, a MainActor observable DuplicateFinderViewModel and a native SwiftUI Table sheet from Tools → Duplicate Finder. WorkspaceViewModel owns this transient presentation and an owner-bound WindowFolderAccess adapter. Nested folder panels attach to the sheet. Existing grants/bookmarks are retained by FolderAccessService. Modal admission excludes competing tools, Workspace management, mutations, window closure and normal Quit until Done. Closing cancels reads; explicit task scopes last until actual task settlement. Volume loss invalidates affected scans. No archive, Settings, entitlement, dependency or queue change.

Choose one folder and recursively inspect it, including hidden entries and package contents. Reuse the established anchored no-follow walker and entry validator through two small internal FolderCompareService methods; do not duplicate or rewrite traversal or change Phase 11 comparison semantics. Regular files become scan inputs. Symlinks/special files are omitted without following/reading their contents, with a visible count. Missing, inaccessible, invalid-name, excessive-depth and detected changed trees fail visibly without a partial result. Known nonlocal cloud directories are refused; no download is requested.

Candidate mode groups literal UTF-8 filenames plus byte size and reads no file contents. It is a heuristic, with an explicit Candidate only label; equal name/size never claims equal contents. Exact mode is separately selected and explicitly started. It prefilters by size only, then streams SHA-256 sequentially through unchanged HashService. Different names never exclude exact matches. Unique-size files need no content read. Validate captured entries before/after each hash and again after all hashes; validate SHA-256 format/algorithm/count and publish groups only when the whole requested scan succeeds. No partial digest/group is published after failure or cancellation. File-level progress uses actual bytes, plus current file/total file count; there is no fabricated total-tree percentage.

Within a scan, device/inode identifies hard-link aliases. Retain the first naturally sorted path as the representative and omit further aliases before grouping/hashing. Show the omission count. Hard links are not independent stored copies, and no reclaimed-space estimate is offered. Candidate grouping therefore applies to these representative paths; it does not exhaustively report every alias name. Exact grouping ignores filename. APFS clones with distinct identities remain distinct files.

Review shows group number, relative path, size, modified date and Candidate only or SHA-256 matches. Users select rows manually; no automatic keep/delete selection, Trash/Delete action, source write or outgoing drag is introduced. A selected row exposes its full path and, for exact groups, the actual full digest. Results show mode, scanned/hashed/omitted counts and actual completion time. Changing mode/root clears results without starting work. Request identities reject stale callbacks even when a provider ignores cancellation. No scan root/result/selection/hash is persisted or replayed on launch.

## Consequences and limits

Results are historical observations, not simultaneous or immutable filesystem snapshots. HashService retains its documented parent-path race and provider limits; entry checks detect observed changes without locking out external writers. SHA-256 grouping establishes matching observed digests, with no forensic acquisition or legal evidentiary claim. Resource forks/extended attributes are outside the data-fork digest. Memory scales with metadata entries, group members and bounded hash buffers, not file lengths. Slow kernel/provider calls can delay cooperative cancellation. Failed exact scans publish no result, so unreadable files cannot silently become a false no-duplicates result.

One folder per scan is sufficient for this phase; choose a common parent to inspect multiple subfolders. No persistent cache/index, automatic scan/hash, comparison rewrite, mutation engine, duplicate deletion, synchronization, export, Batch Rename, search, OCR or Phase 13 functionality. Precise validation and retained runtime diagnostics belong in PROGRESS.md.
