<div align="center">

<img src="docs/images/app-icon.png" width="128" alt="Biểu tượng VieFinder">

# VieFinder

**Trình quản lý tệp native cho macOS: duyệt nhiều khung, chuyển tệp an toàn, bảo vệ thư mục chứng cứ và hoàn tác được. Mọi thứ chạy trên máy.**

![Phiên bản](https://img.shields.io/badge/phi%C3%AAn%20b%E1%BA%A3n-0.1.0%20(build%202)-blue)
![macOS](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift%206-SwiftUI%20%C2%B7%20AppKit-orange?logo=swift)
![Kiểm thử](https://img.shields.io/badge/ki%E1%BB%83m%20th%E1%BB%AD-258%20PASS-brightgreen)
![Thư viện ngoài](https://img.shields.io/badge/th%C6%B0%20vi%E1%BB%87n%20ngo%C3%A0i-kh%C3%B4ng-success)
![Ngôn ngữ](https://img.shields.io/badge/giao%20di%E1%BB%87n-Ti%E1%BA%BFng%20Vi%E1%BB%87t%20%7C%20English-lightgrey)

[**⬇️ Tải VieFinder cho macOS**](https://github.com/nguyenduchai/VieFinder/releases/latest)

<img src="docs/images/main-window.jpg" width="820" alt="Cửa sổ VieFinder: thanh bên, hai khung duyệt và vùng Thông tin">

</div>

---

## Tải về và cài đặt

1. Tải tệp `VieFinder-<phiên bản>-<build>.dmg` tại [Releases](https://github.com/nguyenduchai/VieFinder/releases).
2. Mở DMG, kéo **VieFinder** vào thư mục **Applications**.
3. Mở VieFinder lần đầu. Vì ứng dụng được ký ad-hoc và chưa notarize với Apple, macOS sẽ báo không xác minh được nhà phát triển. Bấm **Xong**, rồi vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, cuộn xuống và bấm **Vẫn mở** cạnh dòng VieFinder. Từ lần sau ứng dụng mở bình thường.

   Hoặc gỡ cờ cách ly bằng Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/VieFinder.app
   ```

4. Đối chiếu checksum (tùy chọn):

   ```bash
   shasum -a 256 -c VieFinder-<phiên bản>-<build>.dmg.sha256
   ```

> [!NOTE]
> VieFinder chạy trên **macOS 14 trở lên**, cả Mac Apple Silicon và Intel. Liquid Glass có trên macOS 26; macOS 14–15 dùng giao diện mờ đục với cùng bố cục.

## Giới thiệu

VieFinder là trình duyệt tệp viết bằng Swift và SwiftUI, dành cho công việc sắp xếp và đối chiếu hồ sơ: mở nhiều thư mục cạnh nhau, chép hoặc chuyển tệp qua hàng đợi có kiểm tra, khóa thư mục chứng cứ để không lỡ tay sửa, và hoàn tác các thao tác sau khi kiểm tra lại từng tệp.

Ứng dụng chạy trong sandbox của macOS, chỉ truy cập thư mục bạn đã chọn. **Không tài khoản, không telemetry, không gửi dữ liệu lên mạng, không thư viện bên ngoài.**

<p align="center"><img src="docs/images/four-panes.jpg" width="820" alt="Bố cục bốn khung: mỗi khung một thư mục, khung 4 ở kiểu xem Biểu tượng"></p>

## Tính năng chính

| | Tính năng | Mô tả |
|---|---|---|
| 🪟 | **Một, hai hoặc bốn khung** | Mỗi khung có thư mục, lịch sử, lựa chọn và kiểu xem riêng (Danh sách, Biểu tượng, Cột); phóng to một khung bằng `⌘⇧↩` |
| 🧭 | **Điều hướng nhanh** | Thanh đường dẫn bấm được hoặc gõ đường dẫn; Đi tới thư mục (`⌘⇧G`) có gợi ý; lọc theo tên khi gõ, không phân biệt dấu (`⌥⌘F`) |
| 🗂️ | **Biểu tượng và cột như Finder** | Biểu tượng hệ thống, cột Kích thước, Loại, Ngày sửa/tạo/thêm và iCloud; khung tự làm mới khi tệp thay đổi trên đĩa |
| 📦 | **Thao tác tệp an toàn** | Sao chép, cắt, dán, nhân bản, đổi tên, tạo thư mục, chuyển vào Thùng rác, kéo thả giữa các khung; xử lý trùng tên Thay thế / Giữ cả hai / Bỏ qua |
| 🚚 | **Hàng đợi chuyển tệp** | Tối đa hai tác vụ cùng lúc, hiện số byte thật và tốc độ, Hủy và Thử lại; tùy chọn đối chiếu SHA-256 sau khi chép |
| 🧺 | **Khay tệp** | Gom tệp từ nhiều thư mục rồi chép hoặc chuyển tất cả vào khung đang làm việc |
| ✏️ | **Đổi tên hàng loạt** | Tiền tố, hậu tố, tìm và thay, ngày, bộ đếm; xem trước đầy đủ trước khi áp dụng |
| ↩️ | **Nhật ký và Hoàn tác** | Ghi mọi thao tác trên máy (`⌥⌘L`), xuất CSV; Hoàn tác/Làm lại 50 thao tác gần nhất sau khi kiểm tra từng mục, không bao giờ ghi đè |
| 🔍 | **Xem nhanh, Thông tin, Tìm kiếm** | Quick Look (Space), Thông tin với EXIF/GPS/PDF, SHA-256 khi cần; tìm theo tên và thuộc tính (`⌘F`); Lệnh nhanh (`⌃⌘P`) |
| 💼 | **Hồ sơ (Workspace)** | Mỗi hồ sơ nhớ bố cục và thư mục, mở trong cửa sổ riêng, khôi phục đầy đủ khi mở lại ứng dụng |
| ☁️ | **Chính sách lưu trữ** | Chỉ lưu cục bộ / Cho phép iCloud / Unrestricted cho từng hồ sơ, kiểm tra trước mọi thao tác ghi |
| 🛡️ | **Chế độ chứng cứ** | Khóa thư mục nguồn chỉ đọc trong ứng dụng, sao chép kèm đối chiếu SHA-256, xuất báo cáo TXT/CSV |
| 💽 | **iCloud Drive và ổ ngoài** | Thanh dung lượng, nút Tháo, trạng thái và lệnh Tải từ iCloud, khôi phục an toàn khi rút ổ |
| 🌐 | **Song ngữ** | Tiếng Việt / English / Theo hệ thống cho toàn bộ giao diện, menu và hộp thoại |

<p align="center"><img src="docs/images/settings.jpg" width="560" alt="Cài đặt VieFinder: Chung, Giao diện, Thao tác tệp, Lưu trữ"></p>

Hướng dẫn chi tiết từng tính năng: [docs/HuongDanSuDung.md](docs/HuongDanSuDung.md).

## Phím tắt

| Lệnh | Phím | | Lệnh | Phím |
|---|:---:|---|---|:---:|
| Cửa sổ mới | `⌘N` | | Một / hai / bốn khung | `⌘1` / `⌘2` / `⌘4` |
| Mở thư mục… | `⌘⇧O` | | Chia đôi trên/dưới | `⌘⇧2` |
| Đi tới thư mục… | `⌘⇧G` | | Phóng to / khôi phục khung | `⌘⇧↩` |
| Quay lại / Tiến tới | `⌘[` / `⌘]` | | Khung kế / khung trước | `⌃⇥` / `⌃⇧⇥` |
| Thư mục chứa | `⌘↑` | | Hiện thông tin | `⌘I` |
| Làm mới | `⌘R` | | Hiện thanh bên | `⌃⌘S` |
| Thư mục mới… | `⌘⇧N` | | Lọc thư mục hiện tại | `⌥⌘F` |
| Nhân bản | `⌘D` | | Tìm kiếm | `⌘F` |
| Hoàn tác / Làm lại | `⌘Z` / `⇧⌘Z` | | Lệnh nhanh | `⌃⌘P` |
| Nhật ký thao tác | `⌥⌘L` | | Hồ sơ mới… | `⌘⌥N` |
| Xem nhanh | `Space` | | Hiện cửa sổ chính | `⌘0` |

## Build từ mã nguồn

### Yêu cầu

- macOS 14 trở lên
- Xcode có macOS SDK và trình biên dịch Swift 6
- Không cần cài thêm gói hay dịch vụ nào

### Build

Mở `VieFinder.xcodeproj`, chọn scheme **VieFinder** và **My Mac**, rồi **Run** (`⌘R`). Chọn signing team của bạn nếu Xcode yêu cầu. Hoặc build Release sạch, ký ad-hoc bằng dòng lệnh:

```bash
./scripts/build.sh Release
```

Script xóa DerivedData cũ trước khi build, đặt bản build ngoài repo (`$TMPDIR/VieFinderBuild`) và kiểm tra chữ ký. Cài bản vừa build làm bản chính thức duy nhất:

```bash
./scripts/install.sh
```

> [!TIP]
> Không để bản build trong iCloud hay thư mục đồng bộ: siêu dữ liệu Finder do dịch vụ đồng bộ gắn vào có thể khiến `codesign` từ chối gói ứng dụng.

## Kiểm thử

Bản hiện tại đạt **258/258 unit test** (Swift Testing, 38 nhóm):

| Bộ kiểm thử | Lệnh |
|---|---|
| Chuỗi VI/EN đầy đủ (774 khóa) | `python3 scripts/check-localization.py` |
| Bản địa hóa + unit test | `./scripts/check.sh` |
| Thêm UI test (XCTest, 15 nhóm) | `./scripts/check.sh --ui` |

Unit test dùng miền cài đặt riêng và thư mục tạm tự tạo. UI test cần phiên đồ họa đã đăng nhập và quyền tự động hóa giao diện cho Xcode; chúng không đóng ứng dụng khác hay đụng tài liệu thật. Kết quả kiểm thử qua từng đợt nằm trong [docs/PROGRESS.md](docs/PROGRESS.md).

## Cấu trúc dự án

```text
VieFinder/
├── VieFinder/                    Mã nguồn ứng dụng (Swift 6, SwiftUI + AppKit)
│   ├── App/                      Điểm vào, menu và phím tắt, điều phối cửa sổ
│   ├── Models/                   Kiểu giá trị Sendable: tệp, hồ sơ, chuyển tệp, nhật ký…
│   ├── ViewModels/               Trạng thái @MainActor cho cửa sổ, khung và công cụ
│   ├── Views/                    Giao diện: MainWindow, FilePane, Sidebar, Inspector, …
│   ├── Services/                 Actor cho hệ thống tệp, bookmark, hash, tìm kiếm, ổ đĩa…
│   ├── QuickLook/                Bảng Quick Look và xem trước trong Thông tin
│   ├── Utilities/                Biểu tượng, hiệu ứng kính, đặt tên khi trùng
│   ├── Tests/                    Unit/ (Swift Testing) và UI/ (XCTest)
│   ├── AppIcon.icon              Biểu tượng Icon Composer (Liquid Glass + .icns dự phòng)
│   └── Localizable.xcstrings     Chuỗi giao diện tiếng Anh và tiếng Việt
├── scripts/                      Build sạch, kiểm thử, cài đặt, DMG, đẩy GitHub và phát hành
├── docs/
│   ├── HuongDanSuDung.md         Hướng dẫn sử dụng
│   ├── architecture.md           Kiến trúc tổng quan
│   ├── adr/                      Các quyết định kiến trúc (ADR)
│   ├── PROGRESS.md               Trạng thái đã kiểm chứng và nhật ký kiểm thử
│   ├── MASTER_SPEC.md            Đặc tả sản phẩm ban đầu
│   └── images/                   Hình minh họa
├── AGENTS.md                     Quy ước build, cài đặt, phát hành và Git
└── VieFinder.xcodeproj           Target VieFinder, VieFinderTests, VieFinderUITests
```

Views không gọi `FileManager` trực tiếp; mọi thao tác hệ thống tệp chạy trong service actor, ngoài luồng giao diện. Swift 6 strict concurrency và warnings-as-errors đang bật.

## Phát hành

Quy ước chi tiết trong [AGENTS.md](AGENTS.md):

1. Mỗi thay đổi được đẩy lên GitHub ngay: commit, push, PR và merge kiểu rebase vào `main`.

   ```bash
   ./scripts/publish.sh -m "Thông điệp commit" -b ten-nhanh
   ```

2. Chốt build bằng một lệnh, từ `main` đã đẩy hết: build Release sạch, kiểm thử, cài làm bản chính thức duy nhất `/Applications/VieFinder.app` (bản cũ vào Thùng rác), đóng gói DMG có kiểm tra, rồi tạo GitHub Release kèm DMG và `.sha256`. Số build tự tăng khi cần.

   ```bash
   ./scripts/release.sh
   ```

   Từng bước riêng lẻ vẫn chạy được: `build.sh Release`, `check.sh`, `install.sh`, `make-dmg.sh`. Bản mới nhất luôn được đánh dấu **Latest** trên GitHub.

3. **Ký Developer ID và notarize** (giống ViePreview): script tự bật khi máy có đủ hai thứ sau, thiếu thì ký ad-hoc như hiện nay và ghi chú phát hành kèm cách mở lần đầu.
   - Chứng chỉ **Developer ID Application** trong Keychain (cần tài khoản Apple Developer Program; chứng chỉ *Apple Development* không dùng được).
   - Hồ sơ notarize tên `VieFinder` trong Keychain, tạo một lần (mật khẩu dành riêng cho ứng dụng lấy ở account.apple.com):

     ```bash
     xcrun notarytool store-credentials VieFinder --apple-id <apple-id> --team-id <team-id>
     ```

   Khi đủ, `build.sh Release` ký app bằng Developer ID kèm timestamp, `make-dmg.sh` ký DMG, gửi Apple notarize, staple, kiểm bằng `spctl`, và bản phát hành mở được ngay không cần **Vẫn mở**.

## Tài liệu

- 📘 [Hướng dẫn sử dụng](docs/HuongDanSuDung.md)
- 🏗️ [Kiến trúc](docs/architecture.md) · [Các ADR](docs/adr/)
- ⚙️ Theo tính năng (tiếng Anh):
  [Cài đặt](docs/settings.md) ·
  [Hàng đợi chuyển tệp](docs/transfers.md) ·
  [Đổi tên hàng loạt](docs/batch-rename.md) ·
  [Tìm kiếm](docs/search.md) ·
  [Chế độ chứng cứ](docs/evidence-mode.md) ·
  [Chính sách lưu trữ](docs/storage-policy.md)
- ✅ [Trạng thái và nhật ký kiểm thử](docs/PROGRESS.md)
- 🧭 [Đặc tả sản phẩm ban đầu](docs/MASTER_SPEC.md)

## Quyền riêng tư và giới hạn

- Mọi xử lý chạy trên máy. Nhật ký chẩn đoán chỉ ghi vào unified log của macOS (`log stream --predicate 'subsystem == "com.local.casefinder"'`).
- Chế độ chứng cứ là bảo vệ **ở mức ứng dụng**, không phải thiết bị chặn ghi phần cứng hay công cụ bảo toàn chứng cứ pháp lý.
- Nhật ký thao tác là bản ghi vận hành, không phải nhật ký kiểm toán pháp lý.
- Ổ ExFAT không hỗ trợ thao tác đổi tên độc quyền mà VieFinder dùng để ghi an toàn, nên VieFinder từ chối ghi thay vì liều ghi đè. Ổ APFS hoạt động đầy đủ.

## Lịch sử phiên bản

| Ngày | Nội dung chính |
|---|---|
| 02/12/2026 | **0.1.0 (build 2)**, quy trình tự động: mỗi chỉnh sửa tự đẩy lên GitHub (`publish.sh`), chốt build tự cài vào `/Applications` và phát hành DMG (`release.sh`) |
| 02/12/2026 | **0.1.0 (build 1)**, bản phát hành DMG đầu tiên trên GitHub; script build/kiểm thử/cài đặt/DMG/phát hành, ảnh chụp màn hình, README và hướng dẫn sử dụng tiếng Việt |
| 01/12/2026 | Biểu tượng tệp và cột như Finder, trạng thái iCloud trực tiếp; gỡ các tính năng ít dùng; khôi phục bố cục bốn khung |
| 25/11/2026 | Nhật ký thao tác và Hoàn tác/Làm lại có kiểm tra |
| 20/11/2026 | Thanh bên mới, bản địa hóa đầy đủ tiếng Anh/tiếng Việt |
| 19/11/2026 | Đổi tên **CaseFinder → VieFinder**, biểu tượng Liquid Glass, thanh đường dẫn, lọc thư mục, Đi tới thư mục, Lệnh nhanh |
| 19/11/2026 | Nhập mã nguồn CaseFinder (giai đoạn 0–16) |

> [!NOTE]
> Bundle ID vẫn là `com.local.casefinder` để hồ sơ, quyền thư mục và cài đặt cũ tiếp tục dùng được. Tài liệu trước ngày 19/11/2026 trong `docs/` giữ tên CaseFinder như lịch sử.

---

<details>
<summary><b>English</b></summary>

**VieFinder** is a native multi-pane file manager for macOS 14+, written in Swift 6 and SwiftUI with no third-party dependencies.

- One, two or four panes, each with its own folder, history and view (List, Icons, Columns).
- Copy, move, rename and batch rename through a checked transfer queue with conflict handling, an Activity Log and verified Undo/Redo.
- Workspaces with per-Workspace storage policy (Local Only, iCloud Allowed, Unrestricted), multiple windows and full session restore.
- Evidence Mode: read-only sources within the app, SHA-256-verified copies and TXT/CSV reports.
- Quick Look, Inspector with EXIF/GPS/PDF metadata, metadata search and Quick Open.
- Sandboxed, local only: no accounts, telemetry or network use. Interface in English and Vietnamese.

Build with `./scripts/build.sh Release`, test with `./scripts/check.sh`, install with `./scripts/install.sh`. See [AGENTS.md](AGENTS.md) and the [architecture overview](docs/architecture.md).

</details>
