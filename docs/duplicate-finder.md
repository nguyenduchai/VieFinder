# Duplicate Finder

Open **Tools → Duplicate Finder…**, choose a folder with the native macOS selector, choose a mode and press **Find Duplicates**. The scan is recursive and read-only, including hidden entries and files inside packages. To scan several subfolders together, choose their common parent. Selecting a mode/folder does not start a scan.

- **Candidates: name + size** groups regular files with the same literal filename and byte size. It does not read file contents or prove equal bytes. Case/Unicode spelling differences remain distinct names.
- **Exact: SHA-256** first groups by size, then explicitly reads same-size files with streaming SHA-256. It finds equal contents even under different names and excludes same-size files with different digests. Unique-size files need no hashing. Empty files can form an exact group too.

The table shows group number, relative path, size, modified date and the result basis. Select files manually to review their full path and, for exact groups, their complete digest. No file is selected automatically and this tool has no delete/Trash or other filesystem mutation command. Group numbers identify this result only; they are not persistent file identities.

Hard-link aliases are counted and omitted: the first naturally sorted path represents each device/inode. Candidate matching applies to those representatives. A pair of hard links alone is not reported as separate duplicate copies. Distinct files, including APFS clones, can still form a group. Links/special items are omitted with a count and are never followed or read as contents. No disk-space recovery estimate is claimed.

Exact scanning shows the current file number and actual bytes read for that file. **Cancel** stops cooperatively and publishes no partial group/digest. **Done** closes the sheet and cancels pending reads. Choosing another root/mode clears old results. An inaccessible/missing/changed entry fails the requested scan visibly; a failed scan is not a successful no-duplicates result. A removed volume clears the results; reconnect and start again explicitly. Known nonlocal cloud content needs prior explicit availability through the existing browser download workflow; this tool requests no download.

Completion time and counts describe a historical observation, not a locked filesystem snapshot. External changes can invalidate displayed matches; run a fresh scan before relying on them. SHA-256 covers the regular file data fork, not resource forks/extended attributes. Reads and provider behavior do not constitute a hardware write blocker. Results, root choice and selection are transient and do not restart after relaunch. Existing accepted folder bookmarks continue through the established application store.

The review belongs to its originating browser window. Finish it before managing that Workspace, opening a competing file dialog, closing the window or quitting. No Batch Rename, search, indexing, OCR or Phase 13 tool is included. See ADR-014 and PROGRESS.md for architecture, validation and limits.
