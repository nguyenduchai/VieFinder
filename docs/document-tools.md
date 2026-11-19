# Advanced Document Tools — Phase 16

Select source documents in a browser pane, then open **Tools → PDF Tools…** or **Tools → Archive Browser & ZIP…**. The sheet belongs to that window and Workspace. It uses the existing folder grants, Evidence protection and Workspace storage policy. Nothing starts automatically; no job, page plan or archive listing replays after relaunch.

## PDF composition

**Load PDF / Images** reads the selected PDF/image inputs. **Add PDF / Images…** adds files using the native chooser; reload after changing inputs. The table shows source file, original page/frame number and added rotation. Its row order is the output order. Select one row to Move Up/Down; select any pages to Rotate 90° or Remove from Plan. Removing a row changes only the plan.

Choose an output folder and a new `.pdf` filename. **Export All Pages** creates a merged PDF from the current plan, including images as PDF pages. **Export Selected Pages** creates one PDF from selected rows in plan order. **Split Each Page** writes a new named folder containing `Page-0001.pdf`, etc., one file for each planned page. Originals remain on disk unchanged.

Encrypted/locked/copying-restricted PDFs are refused; the tool does not ask for passwords. Limits are 100 distinct inputs, 256 MiB combined input, 2,000 pages/frames and 512 MiB per encoded output PDF. Images are oriented and rasterized to a longest edge of 4,000 pixels, with at most 40 megapixels of image-page rasters per export. PDFKit parser/encoder memory is not guaranteed by these limits.

A derivative does not retain digital-signature validity. PDFKit page composition may change form structures, links, outlines, attachments, metadata or compression. Inspect the output and retain the original as the reference. This tool does not edit text/content or modify an original in place.

## Archive browsing and extraction

Choose an archive or select it in the browser before opening the tool, then click **Browse Archive**. Supported inputs are ZIP, TAR, TAR.GZ/TGZ and standalone GZIP. The folder table includes implicit parent directories. Select a folder and press **Open Folder**; **Up** returns to its parent. Browsing writes no extracted data and does not establish payload integrity. A standalone GZIP appears as one file named from its filename without `.gz`; its size is unavailable until extraction.

Choose an output folder and a new extraction-folder name. **Extract Selected** keeps the selected entries' relative paths, including descendants of selected folders. **Extract All** extracts all reviewed members. Both create one complete new folder; neither merges with existing directories. Incomplete output is staged privately and is not published as a complete folder. CRC/truncation/decompression errors fail visibly.

Unsafe paths, links, devices/special entries, encryption, invalid names, duplicate paths and case/Unicode aliases are refused before extraction. Files use private mode 0600, folders 0700; archived ownership, executability, permissions, ACLs and xattrs are not restored. Extracted files are never automatically opened or executed. RAR/7z and encrypted/password workflows are not supported.

## ZIP creation

**Create ZIP** archives the browser selection captured when the tool opened. Close the sheet and change browser selection to choose different source files/folders. Folder contents include hidden files, packages and empty folders; links/special items fail visibly. Choose an output directory outside all input folders and a new `.zip` name. Data streams through the macOS system library; no external process or bundled archive engine is used.

ZIP creation preserves source bytes/metadata but stores data forks and relative names only. It is not the Copy as Evidence workflow and does not preserve source resource forks, ACLs, xattrs, hard-link identity or timestamps in the archive. Use existing metadata-preserving/verified copy tools when those are required.

Archive limits: 8 GiB input, 10,000 actual entries, 20,000 implicit folder/path nodes, 64 components per path, 4,096 path bytes/255 bytes per component, and 4 GiB total declared/actual extracted data or ZIP input data. Oversized or malformed input fails visibly. These are application limits, not a bound on system-parser memory or the duration of a kernel/library call.

## Output safety and cancellation

Every output requires a new name. If a name already exists, choose another name and retry; existing files, links and directories are kept. Writes recheck Evidence and storage policy before commit. Evidence Sources remain readable, while derivative/archive output into a protected source is blocked.

Cancel waits for the current framework/library IO and staging cleanup. A completed commit remains a successful output if cancellation arrived too late. A disconnected volume requires reconnect, reload/rebrowse and explicit retry. Originals are never removed or used as rollback data. External edits/providers, force quit and storage loss are outside an atomic transaction or forensic-snapshot guarantee; owned `.CaseFinder-Document-*` stages may remain after an abrupt failure and need manual inspection. Normal source-change detection does not freeze another application's writes.

See ADR-018 for architecture and PROGRESS.md for measured test/build/native acceptance results.
