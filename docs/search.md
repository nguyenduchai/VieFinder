# Search — Phase 14

Open **Tools → Search…**, press **⌘F**, or click the toolbar Search button. The sheet belongs to the browser window and pane that opened it. Enter a filename or at least one filter, choose a scope, then press **Search**. Editing fields clears old results and does not start another scan.

- **Workspace** searches descendants of the folders saved in all four panes, including panes hidden by the current layout. It searches the active Workspace, rather than the entire catalog or Back/Forward history. Duplicate/nested roots are read once.
- **Current Folder** searches descendants of the originating pane's captured folder. Saved folder searches retain that root even when the pane later navigates elsewhere.
- **Filename contains** is a literal last-component match, ignoring case and accents: `nguyen` can match `Nguyễn-Account.PDF`. It is neither a regex nor a content/path search.
- **Extension** accepts one suffix such as `pdf` or `.PDF`, without case/accent sensitivity. **Minimum/maximum bytes** are inclusive whole-byte limits for regular files. Blank bounds impose no limit. Folder sizes are never recursively calculated; folder-only searches require empty size/extension fields.
- **Modified from / Through** are inclusive calendar days in **UTC**. The result table's **Modified (local)** column uses your Mac's local formatting/time zone. Date filters accept Foundation's distantPast through distantFuture range.

Hidden entries and package contents are included. Symbolic links and special items can match by their own names/metadata; links are never followed and special files are never opened as content. File contents, PDF text, hashes and OCR are never read by Search. Unknown/nonlocal directories, access errors and disconnected volumes require recovery through the existing browser/grant/download actions. No extra permission is granted by searching. A failed effective root or cancellation publishes no partial result.

Select a result to see its complete path. **Show in Pane** checks the recorded entry again, then opens its enclosing folder in the originating pane and selects it when visible. Other panes/windows keep their state. A changed result must be searched again. Hidden entries may remain hidden in the browser. Use the existing browser for Quick Look, Inspector, copy and other explicit operations; Evidence/storage policy still applies. Search itself offers no file mutation.

To save conditions, enter a **Smart Folder name** and click **Save Search**. The query can be saved before it runs. When loading an existing Smart Folder, **Update Saved Search** updates the same ID. Another saved query cannot use the same name in that Workspace. Smart Folders are listed in the Sidebar and survive normal Quit/relaunch. Clicking one restores its fields; press Search explicitly for current results. Workspace queries use the then-current pane roots; folder queries keep their saved root, with bookmark relocation where available.

Right-click a Sidebar Smart Folder and choose **Delete Smart Folder…**, then confirm. This deletes only its saved query. Files on disk remain. Save failure keeps the draft/query in memory and reports the error; use Retry Save before quitting. The existing private, atomic Workspace archive stores query definitions only. No results, file copies, selections, index or automatic replay are stored. Older app builds may drop this optional field if they save the archive; retain a backup before downgrading.

Search is background metadata IO. Progress describes the current effective root and completed metadata entries, without a fabricated percentage. Cancel is cooperative; slow kernel/provider calls must return before scopes/tasks fully settle. Results are historical metadata, not live or immutable filesystem snapshots. Memory depends on entry/match counts, rather than file sizes. There is no Search content cache, full-text index, OCR or Phase 15 implementation.

Phase 15 adds a separate [OCR & Indexed Text tool](ocr.md) for explicitly recognized PDF/image page text and snippets. This filename-search tool keeps its metadata-only behavior.
