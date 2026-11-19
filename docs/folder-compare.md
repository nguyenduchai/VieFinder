# Compare Folders

Use **Tools → Compare Folders…** in a browser window. Choose Left and Right with the native folder selectors, then **Compare Metadata**. This tool reads the folders without changing their contents. It includes nested/hidden entries, empty folders and package contents. The result matches literal relative paths and shows Same, Different, Only Left, Only Right or Unavailable. Use Show to filter the table.

For regular files, metadata Same means size and modification time match; it does not prove equal bytes. Directory rows describe the directory entry type only; inspect their child rows for differences. Links and special files are listed but not followed or content-compared. An unreadable/missing subtree fails the scan visibly instead of publishing a misleading partial comparison.

**Calculate hash for differences** reads only paired regular files currently marked Different. **SHA-256 Selected Pairs** also permits checking metadata-Same files, which can contain different bytes. Hashing is explicit, sequential and streamed. Select a row to inspect its explanation, both complete SHA-256 values and recorded time. No whole-tree hash starts automatically. SHA-256 Same describes observed file contents at that time; later edits can invalidate a result.

Cancel stops pending reads cooperatively; completed rows remain historical and unfinished pairs receive no new hash claim. Done closes the sheet and cancels outstanding work. Choosing other roots clears the previous snapshot. On volume loss, reconnect and run Compare Metadata again; nothing restarts automatically. Cloud-only files must be made available through the existing explicit download workflow before hashing. No download is initiated by comparison.

The comparison belongs to its browser window; native folder panels attach to that sheet. Finish/close it before managing that Workspace, closing its window or quitting. Results and root selection are transient; existing accepted folder bookmarks continue through the established app store. No synchronization, copying, deletion, duplicate detection or later-phase tool is provided.
