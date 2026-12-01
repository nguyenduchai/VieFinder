# Search

Open **Tools → Search…**, press **⌘F**, or click the toolbar Search button. The sheet belongs to the browser window and pane that opened it. Enter a filename or at least one filter, choose a scope, then press **Search**. Editing fields clears old results and does not start another scan.

- **Workspace** searches descendants of the folders saved in all four panes, including panes hidden by the current layout. It searches the active Workspace, rather than the entire catalog or Back/Forward history. Duplicate/nested roots are read once.
- **Current Folder** searches descendants of the originating pane's captured folder.
- **Filename contains** is a literal last-component match, ignoring case and accents: `nguyen` can match `Nguyễn-Account.PDF`. It is neither a regex nor a content/path search.
- **Extension** accepts one suffix such as `pdf` or `.PDF`, without case/accent sensitivity. **Minimum/maximum bytes** are inclusive whole-byte limits for regular files. Blank bounds impose no limit. Folder sizes are never recursively calculated; folder-only searches require empty size/extension fields.
- **Modified from / Through** are inclusive calendar days in **UTC**. The result table's **Modified (local)** column uses your Mac's local formatting/time zone. Date filters accept Foundation's distantPast through distantFuture range.

Hidden entries and package contents are included. Symbolic links and special items can match by their own names/metadata; links are never followed and special files are never opened as content. File contents and hashes are never read by Search. Unknown/nonlocal directories, access errors and disconnected volumes require recovery through the existing browser/grant/download actions. No extra permission is granted by searching. A failed effective root or cancellation publishes no partial result.

Select a result to see its complete path. **Show in Pane** checks the recorded entry again, then opens its enclosing folder in the originating pane and selects it when visible. Other panes/windows keep their state. A changed result must be searched again. Hidden entries may remain hidden in the browser. Use the existing browser for Quick Look, Inspector, copy and other explicit operations; Evidence/storage policy still applies. Search itself offers no file mutation.

Search is background metadata IO. Progress describes the current effective root and completed metadata entries, without a fabricated percentage. Cancel is cooperative; slow kernel/provider calls must return before scopes/tasks fully settle. Results are historical metadata, not live or immutable filesystem snapshots. Memory depends on entry/match counts, rather than file sizes. There is no content cache or full-text index. Saved searches were removed on 2026-11-30.
