# PRODUCT SPECIFICATION
## Native macOS Case File Manager

**Phiên bản đặc tả:** 1.0  
**Nền tảng:** macOS  
**Ngôn ngữ:** Swift  
**UI:** SwiftUI + AppKit khi cần  
**Loại ứng dụng:** Native macOS File Manager / Case Workspace  
**Kiến trúc:** Local-first, privacy-first, modular

---

# 1. TÊN SẢN PHẨM

Tên tạm thời:

**CaseFinder**

Tên này chỉ sử dụng trong quá trình phát triển. Toàn bộ code phải cho phép đổi tên sản phẩm sau này mà không ảnh hưởng kiến trúc.

Bundle identifier tạm:

`com.local.casefinder`

---

# 2. MỤC TIÊU SẢN PHẨM

Xây dựng một ứng dụng quản lý file native macOS dành cho người thường xuyên làm việc với:

- hồ sơ vụ việc;
- tài liệu PDF;
- Word/Excel;
- ảnh;
- video camera;
- USB;
- thẻ nhớ;
- SSD/HDD ngoài;
- file nén;
- dữ liệu sao lưu;
- tài liệu lưu trên iCloud Drive.

Ứng dụng không nhằm clone toàn bộ Finder.

Mục tiêu là kết hợp:

**Finder + Multi-pane File Manager + Workspace + Quick Look + Hash Verification + OCR/Search + File Inspector + Transfer Queue.**

Ứng dụng phải tối ưu cho việc xử lý số lượng lớn tài liệu trong từng vụ việc riêng biệt.

---

# 3. TRIẾT LÝ THIẾT KẾ

## 3.1. Native macOS

Ứng dụng phải:

- sử dụng Swift;
- ưu tiên SwiftUI;
- sử dụng AppKit cho các thành phần SwiftUI chưa đủ mạnh;
- sử dụng API public của Apple;
- có menu bar chuẩn macOS;
- hỗ trợ keyboard shortcut;
- hỗ trợ drag & drop;
- hỗ trợ Dark Mode và Light Mode;
- sử dụng SF Symbols khi phù hợp;
- không sử dụng Electron;
- không sử dụng web UI;
- không nhúng Chromium.

Ứng dụng phải có cảm giác giống một ứng dụng hệ thống macOS.

---

# 4. NGUYÊN TẮC AN TOÀN DỮ LIỆU

Đây là yêu cầu bắt buộc.

## 4.1. Không sửa file ngoài ý muốn

Ứng dụng không được tự động:

- đổi tên;
- thay đổi metadata;
- cập nhật modification date;
- ghi vào file;
- chỉnh sửa file nguồn;
- xóa file.

Mọi thao tác thay đổi filesystem phải do người dùng chủ động thực hiện.

## 4.2. Evidence Source

Một folder hoặc volume có thể được đánh dấu:

`Evidence Source`

Khi được đánh dấu, giao diện hiển thị rõ:

`EVIDENCE — READ ONLY`

Trong chế độ này ứng dụng không cho phép:

- Rename;
- Delete;
- Move;
- New File;
- New Folder;
- Paste vào nguồn;
- chỉnh sửa metadata.

Cho phép:

- Read;
- Preview;
- Hash;
- Copy;
- Copy as Evidence;
- Export metadata.

Lưu ý:

Đây là cơ chế bảo vệ ở tầng ứng dụng, **không được mô tả như write blocker pháp chứng phần cứng và không được coi là cơ chế thu thập forensic chuyên dụng**.

---

# 5. STORAGE POLICY

Mỗi Workspace phải có chính sách lưu trữ riêng.

Enum:

```swift
enum StoragePolicy {
    case localOnly
    case iCloudAllowed
    case unrestricted
}
```

## Local Only

Không cho phép ứng dụng vô tình copy/move tài liệu Workspace vào:

- iCloud Drive;
- thư mục cloud khác được nhận diện.

Nếu người dùng cố thực hiện, phải cảnh báo.

## iCloud Allowed

Cho phép sử dụng:

- iCloud Drive;
- Local;
- External disk.

## Unrestricted

Không áp đặt giới hạn.

Mặc định Workspace mới:

`Local Only`

---

# 6. KIẾN TRÚC GIAO DIỆN CHÍNH

Giao diện chính gồm:

```text
MainWindow
│
├── Toolbar
├── Sidebar
├── WorkspaceContainer
│   └── PaneContainer
│       ├── FilePane
│       ├── FilePane
│       ├── FilePane
│       └── FilePane
│
├── Inspector
└── TransferQueue
```

Mockup logic:

```text
┌─────────────────────────────────────────────────────────────┐
│ ◀ ▶  Workspace: Case A            Search       Inspector   │
├──────────────┬────────────────────────┬─────────────────────┤
│ CASES        │ PANE 1                 │ PANE 2              │
│              │                        │                     │
│ Case A       │ Case Files             │ Evidence USB        │
│ Case B       │                        │ READ ONLY           │
│ Case C       │                        │                     │
│              ├────────────────────────┼─────────────────────┤
│ STORAGE      │ PANE 3                 │ PANE 4              │
│ Local        │                        │                     │
│ iCloud       │ Work                   │ Backup SSD          │
│ SSD          │                        │                     │
│ USB          │                        │                     │
├──────────────┴────────────────────────┴─────────────────────┤
│ Transfer Queue                                             │
└─────────────────────────────────────────────────────────────┘
```

---

# 7. SIDEBAR

Sidebar gồm các section.

## WORKSPACES

Ví dụ:

```text
Kiên Long Bank
GHN Phan Thiết
Thuận Tiến
Vụ việc mới
```

Không hard-code các tên trên.

## FAVORITES

- Desktop
- Documents
- Downloads
- các folder người dùng thêm.

## STORAGE

- iCloud Drive
- Macintosh HD
- external SSD/HDD
- USB
- thẻ nhớ
- network volume nếu macOS đã mount.

## SMART FOLDERS

Các Saved Search.

## TOOLS

- Search
- Duplicate Finder
- Compare Folders
- Transfer Queue
- Activity Log

---

# 8. WORKSPACE

Workspace là thành phần trung tâm của sản phẩm.

Mỗi Workspace lưu:

```swift
Workspace {
    id
    name
    createdAt
    modifiedAt

    storagePolicy

    paneLayout

    panes[]

    favoriteLocations[]

    smartFolders[]

    selectedSidebarItem

    inspectorVisibility

    transferQueueVisibility
}
```

Workspace phải lưu được trạng thái qua lần đóng/mở ứng dụng.

Ví dụ:

```text
Workspace: Case A

Pane 1:
~/Cases/CaseA/Documents

Pane 2:
/Volumes/USB/Evidence

Pane 3:
~/Downloads

Pane 4:
/Volumes/Backup/CaseA
```

Sau khi restart ứng dụng, toàn bộ layout được khôi phục.

---

# 9. MULTI-PANE

Đây là một trong những tính năng quan trọng nhất.

Ứng dụng hỗ trợ:

### One Pane

```text
┌─────────────────────┐
│                     │
│        Pane         │
│                     │
└─────────────────────┘
```

### Vertical Split

```text
┌──────────┬──────────┐
│ Pane 1   │ Pane 2   │
└──────────┴──────────┘
```

### Horizontal Split

```text
┌─────────────────────┐
│ Pane 1              │
├─────────────────────┤
│ Pane 2              │
└─────────────────────┘
```

### Quad

```text
┌──────────┬──────────┐
│ Pane 1   │ Pane 2   │
├──────────┼──────────┤
│ Pane 3   │ Pane 4   │
└──────────┴──────────┘
```

Divider phải resize được bằng chuột.

Kích thước pane phải được lưu trong Workspace.

---

# 10. FILE PANE

Mỗi pane có state độc lập.

```swift
struct PaneState {
    var id: UUID

    var currentURL: URL?

    var backHistory: [URL]
    var forwardHistory: [URL]

    var selectedItems: Set<URL>

    var viewMode: ViewMode
    var sortOption: SortOption
    var sortAscending: Bool

    var showHiddenFiles: Bool
}
```

Mỗi pane phải có:

- Back;
- Forward;
- Path;
- Refresh;
- View Mode;
- Sort;
- Search within folder.

Các pane không được dùng chung navigation state.

---

# 11. FILE VIEW MODES

V1 bắt buộc:

### List View

Columns:

- Name
- Size
- Kind
- Date Modified

Có thể bật thêm:

- Date Created
- Extension

V2:

### Grid View

V3:

### Column View

Column View không bắt buộc trong MVP.

---

# 12. FILE OPERATIONS

Hỗ trợ:

- Open;
- Open With;
- Copy;
- Cut;
- Paste;
- Move;
- Rename;
- Duplicate;
- Move to Trash;
- New Folder;
- Copy Path;
- Copy Filename;
- Reveal in Finder.

Không sử dụng permanent delete làm mặc định.

Permanent delete chỉ xuất hiện khi người dùng bật Advanced Mode.

---

# 13. DRAG & DROP

Phải hỗ trợ drag file:

```text
Pane A → Pane B
```

Quy tắc:

### Cùng volume

Move mặc định.

### Khác volume

Copy mặc định.

### Evidence Source

Không bao giờ Move khỏi Evidence Source.

Chỉ Copy.

UI phải hiển thị hành động trước khi drop:

```text
Copy 14 items
Move 4 items
Copy as Evidence
```

---

# 14. TRANSFER ENGINE

Không thực hiện copy file lớn trực tiếp trên MainActor.

Tạo:

```text
TransferManager
```

và:

```swift
TransferTask
```

Mỗi task lưu:

```swift
TransferTask {
    id
    operation
    sources
    destination
    totalBytes
    completedBytes
    status
    startedAt
    completedAt
}
```

Status:

```swift
queued
running
paused
completed
failed
cancelled
```

Transfer Queue phải hiển thị:

```text
Camera → Evidence
83.2 GB / 128 GB
████████████░░ 65%

85 MB/s
```

Hỗ trợ:

- Queue;
- Cancel;
- Retry;
- Pause nếu implementation cho phép an toàn;
- Clear Completed.

---

# 15. COPY AS EVIDENCE

Context menu:

`Copy as Evidence`

Flow:

```text
Source
   ↓
Calculate SHA-256
   ↓
Copy
   ↓
Calculate SHA-256 Destination
   ↓
Compare
   ↓
Verified / Failed
```

Nếu hash giống nhau:

```text
VERIFIED
Source and destination hashes are identical.
```

Nếu khác:

```text
VERIFICATION FAILED
```

Không được âm thầm bỏ qua lỗi.

---

# 16. HASH SERVICE

Tạo module:

```text
HashService
```

Thuật toán:

### Primary

SHA-256

### Optional

SHA-512

### Compatibility

MD5

UI phải ghi rõ MD5 là giá trị tương thích, không phải thuật toán kiểm tra toàn vẹn chính.

Hash phải stream theo chunk.

Không load file nhiều GB hoàn toàn vào RAM.

---

# 17. VERIFICATION REPORT

Sau Copy as Evidence, cho phép:

```text
Export Verification Report
```

Formats:

- TXT
- CSV
- PDF ở milestone sau.

Report bao gồm:

```text
File Name
Source Path
Destination Path

Size

Creation Date
Modification Date

Source SHA-256
Destination SHA-256

Verification Result

Verification Time
Application Version
```

Không tự động khẳng định report có giá trị chứng cứ pháp lý.

---

# 18. FILE INSPECTOR

Inspector hiển thị ở bên phải.

Sections:

## GENERAL

- Filename
- Extension
- Path
- Size
- Created
- Modified

## FILE SYSTEM

- Volume
- Filesystem nếu xác định được
- Permissions
- Owner nếu API cho phép

## HASH

- SHA-256
- SHA-512
- MD5

Không tính hash tự động cho mọi file.

Chỉ tính:

- khi user yêu cầu;
- hoặc trong Copy as Evidence.

## IMAGE

- Width
- Height
- Format
- EXIF nếu có
- Camera model nếu có
- GPS nếu có.

## VIDEO

- Duration
- Resolution
- Codec
- FPS
- Bitrate nếu có thể đọc.

## AUDIO

- Duration
- Codec
- Sample rate.

## PDF

- Page count
- PDF version nếu xác định được.

---

# 19. QUICK LOOK

Phím:

`Space`

Mở Quick Look cho item đang chọn.

Hỗ trợ behavior tương thích macOS.

Sử dụng API Quick Look public.

Không tự xây trình renderer cho mọi định dạng nếu Quick Look của hệ thống đã hỗ trợ.

---

# 20. ICLOUD DRIVE

iCloud Drive phải xuất hiện như một storage source.

Ứng dụng **không xây cloud synchronization engine riêng cho iCloud Drive**.

File vẫn do macOS/iCloud quản lý.

App chỉ:

- browse;
- preview;
- copy;
- move khi được phép;
- theo dõi trạng thái;
- yêu cầu download file nếu cần.

UI nên phân biệt:

```text
Cloud only
Downloading
Available locally
Uploading
Sync issue
```

Nếu không lấy được chính xác một trạng thái nào từ API public, không được giả lập trạng thái.

---

# 21. EXTERNAL STORAGE

Ứng dụng phải theo dõi:

- USB attach;
- USB detach;
- SSD/HDD attach;
- thẻ nhớ;
- volume mount;
- volume unmount.

Nếu volume bị rút trong quá trình transfer:

- dừng task;
- không crash;
- hiển thị lỗi;
- cho retry nếu volume quay lại.

---

# 22. SEARCH

Có hai mức.

## Folder Search

Tìm trong pane hiện tại.

## Case Search

Tìm trong toàn Workspace.

Search V1:

- filename;
- extension;
- size;
- date.

Search V2:

- PDF text;
- TXT;
- metadata;
- OCR index.

Search phải chạy background.

Không block UI.

---

# 23. OCR

OCR là tính năng V2/V3.

Ưu tiên Apple Vision framework.

Mục tiêu:

```text
PDF scan
    ↓
OCR
    ↓
Indexed text
    ↓
Search
```

Nguyên tắc:

- xử lý local;
- không upload tài liệu lên dịch vụ AI/cloud;
- lưu index riêng;
- không chỉnh sửa file PDF gốc.

Kết quả tìm kiếm:

```text
Hoso01.pdf
Page 37
"... Nguyễn Văn A ..."
```

---

# 24. SEARCH INDEX

Không nhúng text OCR trực tiếp vào file gốc trong V1.

Dữ liệu index lưu trong Application Support.

Ví dụ:

```text
~/Library/Application Support/CaseFinder/
```

Dữ liệu có thể gồm:

```text
workspaces.json
settings.json
indexes/
logs/
cache/
```

Có thể chuyển sang SQLite nếu volume dữ liệu lớn.

Không bắt buộc Core Data.

---

# 25. SMART FOLDERS

Người dùng có thể lưu search:

```text
Nguyễn Văn A
Account 123...
CK933627
HĐTC 189/20
```

Smart Folder chỉ là query.

Không duplicate file.

Ví dụ:

```swift
SmartFolder {
    id
    workspaceID
    name
    query
    filters
}
```

---

# 26. FOLDER COMPARE

Cho phép chọn:

```text
Folder A
vs
Folder B
```

Compare theo:

### Fast

- relative path
- file size
- modified date

### Accurate

SHA-256

UI:

```text
✓ Same
! Different
← Only Left
→ Only Right
```

Cho phép:

`Calculate hash for differences`

Không hash toàn bộ hàng trăm GB mặc định.

---

# 27. DUPLICATE FINDER

Hai mode:

### Candidate Detection

Size + filename.

### Exact Duplicate

SHA-256.

Không xóa duplicate tự động.

Người dùng phải tự chọn file.

---

# 28. BATCH RENAME

Phải có preview.

Ví dụ:

```text
IMG_0001.JPG
IMG_0002.JPG
IMG_0003.JPG
```

Preview:

```text
Anh_hien_truong_001.JPG
Anh_hien_truong_002.JPG
Anh_hien_truong_003.JPG
```

Tính năng:

- Prefix;
- Suffix;
- Counter;
- Find/Replace;
- Date;
- Original filename.

Không rename khi chưa bấm Apply.

---

# 29. PDF TOOLS

Không phải MVP.

Milestone sau hỗ trợ:

- Combine PDFs;
- Split PDF;
- Extract Pages;
- Rotate Pages;
- Images → PDF.

Nguyên tắc:

Không sửa bản gốc mặc định.

Tạo file output mới.

---

# 30. ARCHIVE BROWSER

Milestone sau.

Ưu tiên:

- ZIP;
- TAR;
- GZIP.

7z/RAR chỉ thêm nếu có thư viện phù hợp về giấy phép và kỹ thuật.

Mục tiêu:

```text
evidence.zip
│
├── Documents
├── Camera
└── Images
```

Có thể browse mà chưa extract toàn bộ.

---

# 31. ACTIVITY LOG

Ứng dụng có internal operation log.

Ví dụ:

```text
20:18:32
Copy started
camera01.mp4

20:21:11
Copy completed

20:21:29
SHA-256 verification passed
```

Log dùng để:

- debug;
- xem lịch sử thao tác;
- kiểm tra lỗi.

Không mô tả Activity Log như audit trail pháp lý chính thức.

---

# 32. MULTIPLE WINDOWS

Ứng dụng hỗ trợ:

```text
Window 1
Workspace A

Window 2
Workspace B
```

Mỗi window độc lập.

Có thể mở cùng Workspace trong nhiều cửa sổ nếu kiến trúc hỗ trợ an toàn.

State của mỗi window không được ghi đè lẫn nhau.

---

# 33. MENU BAR

Menu chuẩn:

```text
CaseFinder
File
Edit
View
Go
Workspace
Tools
Window
Help
```

Ví dụ:

## File

```text
New Window
New Folder
Open
Open With
Quick Look
Get Info
Close Window
```

## View

```text
Show Sidebar
Show Inspector
Show Transfer Queue

One Pane
Split Vertical
Split Horizontal
Quad

List
Grid
```

## Go

```text
Back
Forward
Enclosing Folder

Desktop
Documents
Downloads
iCloud Drive
```

---

# 34. KEYBOARD SHORTCUTS

Bắt buộc:

```text
⌘N        New Window
⌘⇧N       New Folder

⌘C        Copy
⌘V        Paste
⌘X        Cut

⌘⌫        Move to Trash

⌘I        Inspector

Space     Quick Look

⌘F        Search

⌘[        Back
⌘]        Forward

⌘1        One Pane
⌘2        Vertical Split
⌘⇧2       Horizontal Split
⌘4        Quad Pane
```

Shortcut không được xung đột nghiêm trọng với quy ước macOS.

---

# 35. PERFORMANCE REQUIREMENTS

App phải xử lý ổn định folder:

- 10.000 file;
- file video > 20 GB;
- transfer > 100 GB.

Không yêu cầu load metadata sâu của 10.000 file cùng lúc.

Dùng:

- lazy loading;
- async tasks;
- caching;
- incremental updates.

Không block MainActor khi:

- calculate hash;
- copy;
- enumerate folder lớn;
- OCR;
- compare;
- calculate folder size.

---

# 36. MEMORY REQUIREMENTS

Không được:

```swift
Data(contentsOf: hugeFileURL)
```

đối với file lớn để hash/copy.

Phải sử dụng streaming/chunking.

Mục tiêu:

File 100 GB không làm memory usage tăng tương ứng với kích thước file.

---

# 37. CONCURRENCY

Sử dụng Swift Concurrency.

Các service nên dùng:

```swift
actor
```

khi phù hợp.

Ví dụ:

```text
TransferManager
HashService
SearchIndexer
MetadataService
```

UI update quay lại MainActor.

Tránh:

- race condition;
- shared mutable state không bảo vệ;
- blocking synchronous IO trên MainActor.

---

# 38. ARCHITECTURE

Đề xuất:

**MVVM + Service Layer**

Không xây Clean Architecture quá phức tạp.

Cấu trúc:

```text
CaseFinder/
│
├── App/
│
├── Models/
│
├── Views/
│   ├── MainWindow/
│   ├── Sidebar/
│   ├── FilePane/
│   ├── Inspector/
│   ├── TransferQueue/
│   └── Search/
│
├── ViewModels/
│
├── Services/
│   ├── FileSystemService/
│   ├── TransferService/
│   ├── HashService/
│   ├── MetadataService/
│   ├── SearchService/
│   ├── WorkspaceService/
│   └── VolumeService/
│
├── QuickLook/
│
├── Utilities/
│
└── Tests/
```

---

# 39. FILESYSTEM ABSTRACTION

Không để SwiftUI View trực tiếp gọi `FileManager` khắp nơi.

Tạo protocol:

```swift
protocol FileSystemProviding {
    func contents(of url: URL) async throws -> [FileItem]

    func copy(
        from source: URL,
        to destination: URL
    ) async throws

    func move(
        from source: URL,
        to destination: URL
    ) async throws

    func rename(
        item: URL,
        to newName: String
    ) async throws

    func moveToTrash(_ url: URL) async throws
}
```

Mục đích:

- test;
- mock;
- thay đổi implementation;
- đảm bảo UI không phụ thuộc trực tiếp filesystem.

---

# 40. CORE MODEL

```swift
struct FileItem: Identifiable, Hashable {
    let id: URL

    let url: URL

    let name: String
    let fileExtension: String?

    let isDirectory: Bool

    let size: Int64?

    let creationDate: Date?
    let modificationDate: Date?

    let contentType: String?

    let isHidden: Bool
}
```

Không dùng filename làm ID.

URL hoặc stable identifier phải được ưu tiên.

---

# 41. ERROR HANDLING

Không sử dụng:

```swift
try!
```

hoặc:

```swift
fatalError()
```

cho lỗi filesystem thông thường.

Tất cả lỗi phải có:

```swift
LocalizedError
```

UI phải hiển thị thông tin có ích.

Ví dụ:

```text
Unable to copy camera01.mp4

Reason:
Destination volume has insufficient free space.

Required:
12.4 GB

Available:
8.2 GB
```

---

# 42. FILE CONFLICT

Nếu destination đã có file cùng tên:

```text
camera01.mp4 already exists.
```

Cho phép:

- Replace;
- Keep Both;
- Skip;
- Cancel.

Với nhiều file:

`Apply to all`

Không replace mặc định.

---

# 43. STATE RESTORATION

Lưu:

- window size;
- window position nếu phù hợp;
- active Workspace;
- pane layout;
- pane URLs;
- split sizes;
- selected view mode;
- sidebar visibility;
- inspector visibility.

Không bắt buộc lưu selection file.

---

# 44. SETTINGS

Settings sections:

## General

- Restore previous session
- Default Workspace layout
- Show hidden files
- Confirm before Trash

## Transfers

- Concurrent transfer count
- Verify copies

## Hash

- SHA-256
- SHA-512
- MD5 compatibility

## Storage

- Default Workspace storage policy

## Advanced

- Enable permanent delete
- Show filesystem details
- Logging level

---

# 45. PRIVACY

Ứng dụng phải local-first.

Không có:

- telemetry;
- analytics;
- crash upload;
- AI cloud;
- remote database

trong V1.

Nếu sau này thêm telemetry phải là opt-in.

---

# 46. NETWORK

Core app phải hoạt động hoàn toàn offline.

Không có Internet vẫn phải sử dụng được:

- file manager;
- Workspace;
- hash;
- compare;
- Quick Look;
- transfer;
- Inspector.

---

# 47. SANDBOX

Trong giai đoạn development, đánh giá kỹ phạm vi truy cập filesystem cần thiết.

Nếu sử dụng App Sandbox:

- sử dụng user-selected folders;
- security-scoped bookmarks;
- persist permission khi cần.

Không tắt sandbox chỉ để né vấn đề kiến trúc mà không ghi nhận trade-off.

Codex phải ghi rõ nếu một tính năng yêu cầu entitlement hoặc thay đổi sandbox strategy.

---

# 48. ACCESSIBILITY

Các thành phần quan trọng phải có:

- accessibility label;
- keyboard navigation;
- VoiceOver-compatible controls khi hợp lý.

Không tạo custom control nếu native component đáp ứng được.

---

# 49. DESIGN LANGUAGE

Phong cách:

- native macOS;
- minimal;
- information-dense;
- professional;
- không màu mè;
- không glassmorphism quá mức.

Màu:

- sử dụng semantic colors của hệ thống;
- không hard-code màu cho Light/Dark Mode.

Evidence Source:

sử dụng biểu tượng khóa và trạng thái rõ.

Không phụ thuộc màu đỏ duy nhất để truyền tải trạng thái.

---

# 50. UI COMPONENTS

Các component tái sử dụng:

```text
FileRow
FileIcon
PathBar
PaneToolbar
StorageBadge
EvidenceBadge
HashStatusView
TransferProgressView
EmptyStateView
ErrorStateView
InspectorSection
SearchResultRow
WorkspaceRow
```

Không duplicate UI code giữa các pane.

---

# 51. TESTING STRATEGY

Bắt buộc unit tests cho:

- HashService;
- Workspace serialization;
- filename conflict resolver;
- batch rename engine;
- compare algorithm;
- storage policy enforcement.

Integration tests:

- copy;
- move;
- rename;
- trash;
- large file hashing;
- external volume loss.

UI tests cơ bản:

- launch;
- open folder;
- split pane;
- switch Workspace;
- Quick Look invocation.

---

# 52. TEST DATA

Không sử dụng dữ liệu nghiệp vụ thật trong test repository.

Sinh test fixtures:

```text
TestCase/
├── Documents/
├── Images/
├── Videos/
└── Evidence/
```

Tên file giả.

---

# 53. DEFINITION OF DONE

Một feature chỉ được coi là hoàn thành khi:

1. Build thành công.
2. Không còn compiler error.
3. Không có warning nghiêm trọng do code mới.
4. Unit tests liên quan pass.
5. Không crash trong happy path.
6. Error state được xử lý.
7. Light/Dark Mode hoạt động.
8. Không block UI.
9. Không phá feature milestone trước.
10. README/CHANGELOG được cập nhật nếu cần.

---

# 54. ROADMAP PHÁT TRIỂN

---

## PHASE 0 — FOUNDATION

Mục tiêu:

Dựng project sạch.

Thực hiện:

- Xcode macOS project;
- SwiftUI lifecycle;
- MVVM + Service layer;
- folder structure;
- app menu;
- settings foundation;
- logging;
- unit test target.

Kết quả:

App mở được với empty MainWindow.

Không implement file browser phức tạp ở phase này.

---

## PHASE 1 — FILE BROWSER CORE

Thực hiện:

- FileItem model;
- FileSystemService;
- folder enumeration;
- List View;
- path navigation;
- Back;
- Forward;
- folder double-click;
- file open;
- sidebar basic;
- Desktop/Documents/Downloads.

Acceptance:

Có thể dùng app như một file browser cơ bản.

---

## PHASE 2 — FILE OPERATIONS

Thêm:

- Copy;
- Move;
- Rename;
- Duplicate;
- New Folder;
- Trash;
- conflict dialog;
- drag & drop.

Acceptance:

Các thao tác không block UI và có xử lý lỗi.

---

## PHASE 3 — MULTI-PANE

Thêm:

- One Pane;
- Vertical Split;
- Horizontal Split;
- Quad;
- independent navigation state;
- resize divider;
- active pane;
- drag giữa panes.

Acceptance:

4 pane hoạt động độc lập.

---

## PHASE 4 — WORKSPACES

Thêm:

- create Workspace;
- rename Workspace;
- delete Workspace;
- Workspace persistence;
- restore layout;
- restore paths;
- storage policy.

Acceptance:

Quit app → reopen → Workspace được phục hồi đúng.

---

## PHASE 5 — MULTIPLE WINDOWS

Thêm:

- New Window;
- open Workspace in window;
- independent window state;
- state restoration.

Acceptance:

Hai Workspace có thể hoạt động đồng thời ở hai cửa sổ.

---

## PHASE 6 — ICLOUD + EXTERNAL VOLUMES

Thêm:

- iCloud Drive source;
- mounted volumes;
- volume monitoring;
- USB/SSD detection;
- unmount handling;
- cloud-state UI nếu API public cung cấp.

Acceptance:

Rút USB không làm app crash.

---

## PHASE 7 — QUICK LOOK + INSPECTOR

Thêm:

- Space Quick Look;
- Inspector;
- image metadata;
- video metadata;
- PDF page count;
- filesystem metadata.

Acceptance:

Chọn file → Inspector thay đổi nhanh, không block scrolling.

---

## PHASE 8 — HASH

Thêm:

- SHA-256;
- SHA-512;
- MD5 compatibility;
- streaming hash;
- cancel operation;
- copy hash.

Acceptance:

Hash file lớn mà RAM không tăng tương ứng file size.

---

## PHASE 9 — EVIDENCE MODE

Thêm:

- Mark as Evidence Source;
- lock badge;
- disable write operations;
- Copy as Evidence;
- source/destination SHA-256 compare;
- verification status;
- TXT/CSV verification report.

Acceptance:

Không thể Rename/Delete/Move file nguồn qua UI khi Evidence Mode đang bật.

---

## PHASE 10 — TRANSFER QUEUE

Thêm:

- TransferManager;
- multiple tasks;
- progress;
- byte count;
- speed;
- queue;
- cancel;
- retry.

Acceptance:

Copy nhiều file lớn đồng thời mà UI vẫn responsive.

---

## PHASE 11 — FOLDER COMPARE

Thêm:

- compare metadata;
- only-left;
- only-right;
- different;
- same;
- optional hash compare.

---

## PHASE 12 — DUPLICATE FINDER

Thêm:

- candidate detection;
- exact SHA-256 duplicate;
- review UI.

Không tự động delete.

---

## PHASE 13 — BATCH RENAME

Thêm:

- prefix;
- suffix;
- counter;
- replace;
- preview;
- rollback/undo khi khả thi.

---

## PHASE 14 — SEARCH

Thêm:

- Workspace filename search;
- filters;
- saved searches;
- Smart Folders.

---

## PHASE 15 — OCR

Thêm:

- Apple Vision OCR;
- OCR queue;
- local index;
- PDF page mapping;
- search result snippet.

Không thay đổi tài liệu gốc.

---

## PHASE 16 — ADVANCED DOCUMENT TOOLS

Thêm sau cùng:

- PDF merge;
- PDF split;
- PDF pages;
- Archive Browser;
- ZIP handling.

Không để các feature này làm phức tạp core filesystem.

---

# 55. ƯU TIÊN PHÁT HÀNH

## MVP

Các phase:

0–10.

MVP gồm:

- Native File Browser;
- Multi-pane;
- Workspace;
- Multiple Window;
- iCloud/external storage;
- Quick Look;
- Inspector;
- Hash;
- Evidence Mode;
- Copy Verification;
- Transfer Queue.

Đây đã là một sản phẩm sử dụng thực tế được.

## V1.5

- Compare Folder;
- Duplicate Finder;
- Batch Rename.

## V2

- Full-text search;
- OCR;
- Smart Folders.

## V3

- PDF tools;
- Archive browser;
- plugin architecture nếu thực sự cần.

---

# 56. NHỮNG THỨ KHÔNG LÀM Ở V1

Không implement:

- AI chatbot;
- online account;
- cloud backend riêng;
- collaboration;
- database server;
- custom iCloud sync protocol;
- forensic disk imaging;
- deleted file recovery;
- physical write blocker;
- memory forensics;
- packet capture;
- full clone Finder;
- RAR writer;
- FTP client.

Giữ scope tập trung.

---

# 57. CODING RULES CHO CODEX

Codex phải tuân thủ:

1. Không viết toàn bộ ứng dụng trong một lần.

2. Chỉ thực hiện phase được yêu cầu.

3. Trước khi sửa code:
   - đọc project hiện tại;
   - hiểu architecture;
   - xác định module bị ảnh hưởng.

4. Không rewrite file không liên quan.

5. Không thay architecture đã ổn định nếu không có lý do rõ ràng.

6. Không thêm dependency bên thứ ba nếu Apple framework có thể thực hiện tốt.

7. Nếu bắt buộc dependency:
   - giải thích lý do;
   - kiểm tra license;
   - không tự động thêm dependency khi chưa cần.

8. Không dùng placeholder fake behavior để tuyên bố feature hoàn thành.

9. Không fake:
   - iCloud sync status;
   - hash;
   - filesystem metadata;
   - copy progress.

10. Không hard-code đường dẫn của máy developer.

11. Không dùng dữ liệu thật.

12. Sau mỗi phase:
   - build;
   - run tests;
   - sửa lỗi;
   - kiểm tra regression;
   - cập nhật `PROGRESS.md`.

---

# 58. PROGRESS FILE

Codex phải duy trì:

`PROGRESS.md`

Ví dụ:

```text
# Current Phase

Phase 3 — Multi-pane

# Completed

[x] One Pane
[x] Vertical Split
[x] Horizontal Split
[x] Independent navigation state
[ ] Quad Pane

# Known Issues

None

# Tests

18 passed
0 failed

# Next

Implement Quad Pane.
```

Không dựa vào chat history để nhớ trạng thái dự án.

Repo phải là nguồn sự thật.

---

# 59. ARCHITECTURE DECISION RECORDS

Tạo folder:

```text
/docs/adr/
```

Các quyết định quan trọng ghi thành ADR.

Ví dụ:

```text
ADR-001 SwiftUI + AppKit
ADR-002 Workspace Persistence
ADR-003 File Access Strategy
ADR-004 App Sandbox Strategy
ADR-005 Transfer Engine
```

Mục đích:

Codex về sau không tự đảo kiến trúc.

---

# 60. DOCUMENTATION

Repo cuối cùng tối thiểu gồm:

```text
README.md
MASTER_SPEC.md
PROGRESS.md

docs/
├── architecture.md
├── storage-policy.md
├── evidence-mode.md
└── adr/
```

---

# 61. MASTER INSTRUCTION CHO CODEX

Khi bắt đầu dự án, sử dụng yêu cầu sau:

> Build a production-quality native macOS application according to `MASTER_SPEC.md`.
>
> Do not attempt to implement the whole specification at once.
>
> Work strictly phase by phase.
>
> Start with Phase 0 only.
>
> Before coding, inspect the repository and propose the minimal architecture necessary for the current phase while keeping future phases possible.
>
> Prefer Apple public frameworks and native macOS behavior.
>
> Use SwiftUI for high-level UI and AppKit only where it materially improves native macOS behavior or performance.
>
> Keep filesystem operations out of SwiftUI views.
>
> Keep long-running file IO, hashing, indexing, OCR and transfers off the MainActor.
>
> Never fake filesystem, iCloud, hash, metadata or progress states.
>
> Do not add unnecessary third-party dependencies.
>
> Preserve existing working functionality.
>
> After implementing the current phase:
>
> 1. Build the application.
> 2. Run all tests.
> 3. Fix compiler errors.
> 4. Fix test failures.
> 5. Check for regressions.
> 6. Update `PROGRESS.md`.
> 7. Summarize exactly what was changed.
> 8. Stop.
>
> Do not begin the next phase until explicitly requested.

---

# 62. PROMPT CHO MỖI PHASE

Sau Phase 0, không cần gửi lại toàn bộ đặc tả.

Dùng:

> Read `MASTER_SPEC.md`, `PROGRESS.md`, the current source tree and relevant ADRs.
>
> Continue with Phase N only.
>
> First inspect the existing implementation and tests.
>
> Implement only the requirements belonging to Phase N.
>
> Preserve all completed functionality.
>
> Do not prematurely implement later phases unless a small architectural abstraction is strictly necessary.
>
> Build and test the project after implementation.
>
> Resolve all errors introduced by this phase.
>
> Update `PROGRESS.md`.
>
> Stop when Phase N is complete.

---

# 63. PROMPT KIỂM TRA SAU MỖI MILESTONE

Sau khoảng 3 phase, yêu cầu Codex audit:

> Perform a codebase audit without adding new product features.
>
> Compare the current implementation against `MASTER_SPEC.md`, `PROGRESS.md`, and existing ADRs.
>
> Check:
>
> - architecture consistency;
> - concurrency safety;
> - MainActor misuse;
> - filesystem safety;
> - duplicated code;
> - memory behavior;
> - large-directory performance;
> - error handling;
> - state restoration;
> - accessibility;
> - unit-test coverage;
> - regression risks.
>
> Fix only verified architectural or quality issues.
>
> Do not implement features from future phases.
>
> Build and run all tests afterward.
>
> Document changes in `PROGRESS.md`.

---

# 64. PRODUCT SUCCESS CRITERIA

Ứng dụng đạt mục tiêu ban đầu khi người dùng có thể thực hiện workflow sau:

```text
Open CaseFinder

↓
Open Workspace

↓
Pane 1:
Case Documents

Pane 2:
USB / SD Card

Pane 3:
Working Documents

Pane 4:
Backup SSD

↓
Mark USB as Evidence Source

↓
Preview files

↓
Inspect metadata

↓
Select camera video

↓
Copy as Evidence

↓
SHA-256 Source

↓
Copy

↓
SHA-256 Destination

↓
Verification Passed

↓
Export Verification Report

↓
Continue working without leaving the application
```

Nếu workflow trên hoạt động ổn định, nhanh, rõ ràng và không gây thay đổi ngoài ý muốn lên nguồn dữ liệu thì core product được coi là thành công.

---

# 65. NGUYÊN TẮC CUỐI CÙNG

Ưu tiên theo thứ tự:

```text
Data Safety
    ↓
Correctness
    ↓
Reliability
    ↓
Native macOS UX
    ↓
Performance
    ↓
Features
    ↓
Visual Effects
```

Không đánh đổi độ an toàn dữ liệu để lấy animation hoặc UI đẹp.

Không đánh đổi kiến trúc ổn định để hoàn thành nhiều tính năng nhanh hơn.

Xây dựng từng phase nhỏ, build được, test được và sử dụng được trước khi chuyển sang phase tiếp theo.
