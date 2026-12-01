<div align="center">

<img src="docs/images/icon.png" width="128" alt="VieFinder icon">

# VieFinder

**A native, multi-pane file manager for macOS, written in Swift and SwiftUI.**

Browse up to four folders side by side, move files through a safe transfer queue,
protect evidence folders from accidental writes, and undo what you did, all on your Mac with no network calls.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF)
![No dependencies](https://img.shields.io/badge/dependencies-none-success)
![Languages](https://img.shields.io/badge/lang-English%20%7C%20Ti%E1%BA%BFng%20Vi%E1%BB%87t-blueviolet)

[Features](#features) · [Shortcuts](#keyboard-shortcuts) · [Build](#build-and-run) · [Tests](#tests) · [Docs](#documentation) · [Tiếng Việt](#tiếng-việt)

</div>

---

## Features

### 🗂 Browse
- **One, two or four panes.** Each pane has its own folder, history, selection and view (List, Icons or Columns). Drag the dividers to resize, and zoom one pane with `⌘⇧↩`.
- **Breadcrumb path bar.** Click a folder to jump to it, or type a path (`/…`, `~/…`, `file://…`). **Go to Folder** (`⌘⇧G`) suggests recent folders, Favorites and volumes.
- **Filter as you type** (`⌥⌘F`): narrow the current folder by name, ignoring case and accents.
- **Finder-style icons and columns:** Size, Kind, Date Modified/Created/Added and iCloud status. Right-click the header to pick columns.
- **Live refresh:** panes update when files change on disk (FSEvents) and keep your selection.

### 📦 Manage files
- Copy, Cut, Paste, Duplicate, Rename, New Folder and Move to Trash, from the menu, context menu or drag and drop between panes.
- **Conflict handling:** Replace, Keep Both, Skip or Cancel, with *Apply to all*. Replaced items go to the Trash and are never deleted outright.
- **Transfer Queue:** up to two transfers run at once with real byte progress and speed, plus Cancel and Retry.
- **File Shelf:** collect files from several folders, then copy or move them all to the active pane.
- **Batch Rename** with a live preview: prefix/suffix, find & replace, date and counter rules.
- **Activity Log & Undo** (`⌥⌘L`, `⌘Z`): every operation is recorded locally. Undo checks each item first and never overwrites anything.

### 🔍 Inspect and search
- **Quick Look** (Space) and an **Inspector** (`⌘I`) with file-system, image EXIF/GPS, media and PDF metadata.
- **SHA-256 hashing** on demand, with optional hash verification after copies.
- **Search** (`⌘F`) by name, extension, kind, size and modified date across the Workspace's folders. It reads metadata only, never file contents.
- **Quick Open** (`⌃⌘P`): jump to any Workspace, recent folder, pane, Favorite or command.

### 🛡 Workspaces and safety
- **Workspaces** remember panes, history, layout and dividers. Each one can open in its own window, and the whole session is restored on relaunch.
- **Storage policy** per Workspace: *Local Only*, *iCloud Allowed* or *Unrestricted*, checked before every write.
- **Evidence Mode:** mark folders as read-only Evidence Sources, copy out with SHA-256 verification and export TXT/CSV reports.
- **iCloud Drive and external volumes** in the sidebar, with capacity bars, eject, download-from-iCloud and safe recovery when a disk disconnects.
- **Sandboxed** with per-folder access grants. No Full Disk Access, telemetry or network use.

### 🎨 Native look
- **Liquid Glass** toolbar and controls on macOS 26, with an opaque fallback on macOS 14–15.
- Fully localized in **English** and **Tiếng Việt**. The interface follows the system language, or you can choose one in Settings.

---

## Keyboard shortcuts

| Action | Shortcut | | Action | Shortcut |
| --- | :---: | --- | --- | :---: |
| New Window | `⌘N` | | One / Two / Four panes | `⌘1` / `⌘2` / `⌘4` |
| Open Folder… | `⌘⇧O` | | Horizontal split | `⌘⇧2` |
| Go to Folder… | `⌘⇧G` | | Zoom / restore pane | `⌘⇧↩` |
| Back / Forward | `⌘[` / `⌘]` | | Next / previous pane | `⌃⇥` / `⌃⇧⇥` |
| Enclosing Folder | `⌘↑` | | Show Inspector | `⌘I` |
| Refresh | `⌘R` | | Show Sidebar | `⌃⌘S` |
| New Folder | `⌘⇧N` | | Filter current folder | `⌥⌘F` |
| Duplicate | `⌘D` | | Search | `⌘F` |
| Undo / Redo | `⌘Z` / `⌘⇧Z` | | Quick Open / Commands | `⌃⌘P` |
| Activity Log | `⌥⌘L` | | New Workspace | `⌘⌥N` |
| Quick Look | `Space` | | Show Main Window | `⌘0` |

---

## Requirements

| | |
| --- | --- |
| **macOS** | 14.0 Sonoma or later (Liquid Glass on macOS 26+) |
| **Xcode** | A version with the macOS SDK and Swift 6 compiler |
| **Dependencies** | None: no packages, services or network access |

## Build and run

**In Xcode:** open `VieFinder.xcodeproj`, choose the **VieFinder** scheme and **My Mac**, then press **Run** (`⌘R`). If Xcode asks, pick your own development team.

**From the command line** (ad-hoc signed, no team needed):

```bash
xcodebuild -project VieFinder.xcodeproj -scheme VieFinder \
  -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData" \
  CODE_SIGN_IDENTITY=- clean build
```

```bash
open "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData/Build/Products/Release/VieFinder.app"
```

> [!TIP]
> Keep build products outside iCloud or other synced folders. Finder metadata injected by sync providers can make code signing reject the app bundle.

## Tests

The shared scheme runs hosted **Swift Testing** unit tests and native **XCTest** UI tests:

```bash
xcodebuild -project VieFinder.xcodeproj -scheme VieFinder \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "${TMPDIR:-/tmp}/VieFinderBuild/DerivedData" \
  -resultBundlePath "${TMPDIR:-/tmp}/VieFinderBuild/Tests-$(date +%s).xcresult" \
  CODE_SIGN_IDENTITY=- test
```

Unit tests use disposable preference domains and temporary folders. UI tests need a logged-in graphical session with permission for Xcode UI automation.

## Project structure

```text
VieFinder/
├── App/            App entry point, menu commands, window coordinator
├── Models/         Sendable value types (files, Workspaces, transfers, journal…)
├── ViewModels/     @MainActor observable state per window, pane and tool
├── Views/          SwiftUI views: MainWindow, FilePane, Sidebar, Inspector, …
├── Services/       Actors for file system, bookmarks, hashing, search, volumes…
├── QuickLook/      Quick Look panel and inline preview
├── Utilities/      Icons, glass styling, conflict naming helpers
├── Tests/          Unit/ (Swift Testing) and UI/ (XCTest)
├── AppIcon.icon    Icon Composer document (Liquid Glass + .icns fallback)
└── Localizable.xcstrings   English + Vietnamese strings
docs/               Architecture, ADRs, feature guides, progress log
```

Swift 6 strict concurrency and warnings-as-errors are enabled. Views never touch `FileManager` directly; all file system work runs in service actors off the main thread.

## Documentation

| Topic | Document |
| --- | --- |
| Architecture overview | [docs/architecture.md](docs/architecture.md) |
| Architecture decisions | [docs/adr/](docs/adr/) |
| Settings | [docs/settings.md](docs/settings.md) |
| Transfer Queue | [docs/transfers.md](docs/transfers.md) |
| Batch Rename | [docs/batch-rename.md](docs/batch-rename.md) |
| Search | [docs/search.md](docs/search.md) |
| Evidence Mode | [docs/evidence-mode.md](docs/evidence-mode.md) |
| Storage policy | [docs/storage-policy.md](docs/storage-policy.md) |
| Verified status and test log | [docs/PROGRESS.md](docs/PROGRESS.md) |
| Original product spec (Vietnamese) | [docs/MASTER_SPEC.md](docs/MASTER_SPEC.md) |

## Privacy and limits

- Everything runs locally. Logs go to Apple's unified log only (`log stream --predicate 'subsystem == "com.local.casefinder"'`).
- Evidence Mode is **app-level** protection, not a hardware write blocker or a legal chain-of-custody tool.
- The Activity Log is an operational record, not a legal audit trail.
- ExFAT volumes reject the exclusive rename that safe writes rely on, so VieFinder refuses those writes rather than risk overwriting files. APFS is fully supported.

> [!NOTE]
> The app was renamed from **CaseFinder** to **VieFinder** on 2026-11-19. The bundle identifier stays `com.local.casefinder` so existing Workspaces, folder grants and settings keep working. Older records in `docs/` still use the old name.

---

## Tiếng Việt

**VieFinder** là trình quản lý tệp gốc cho macOS, viết bằng Swift và SwiftUI, giao diện đầy đủ tiếng Việt.

- **1, 2 hoặc 4 ô duyệt** song song, mỗi ô có thư mục, lịch sử và chế độ xem riêng (Danh sách, Biểu tượng, Cột).
- **Sao chép, di chuyển, đổi tên hàng loạt** qua hàng đợi an toàn: có xem trước, xử lý trùng tên, và **Hoàn tác** (`⌘Z`) sau khi kiểm tra từng tệp.
- **Hồ sơ (Workspace)** lưu bố cục và thư mục, khôi phục khi mở lại. Mỗi hồ sơ có **chính sách lưu trữ** riêng: chỉ cục bộ, cho phép iCloud hoặc không giới hạn.
- **Chế độ Chứng cứ:** khóa thư mục chỉ đọc, sao chép kèm kiểm tra SHA-256 và xuất báo cáo TXT/CSV.
- **Tìm kiếm** theo tên và thuộc tính, **Quick Look**, **Inspector**, **Nhật ký hoạt động**.
- Chạy hoàn toàn trên máy: không theo dõi, không gửi dữ liệu ra ngoài.

Mở `VieFinder.xcodeproj` trong Xcode và bấm **Run**. Ngôn ngữ giao diện chọn được tại **Cài đặt › Chung › Ngôn ngữ giao diện**.
