# VieFinder — quy ước làm việc

Kho GitHub: `https://github.com/nguyenduchai/VieFinder`. Bản sao làm việc nằm ở `~/Developer/VieFinder`, ngoài iCloud Documents. Ứng dụng đổi tên từ CaseFinder thành VieFinder ngày 19/11/2026; bundle ID giữ `com.local.casefinder` để Workspace, quyền thư mục, Evidence Source và cài đặt cũ tiếp tục dùng được.

## Build và kiểm thử

- **Dọn trước mỗi lần build** (người dùng chốt 19/11/2026): không build chồng lên bản cũ. Các script tự xóa DerivedData trước khi build.
- Mọi bản build nằm ngoài repo và ngoài thư mục đồng bộ iCloud, mặc định `$TMPDIR/VieFinderBuild` (đổi bằng `VIEFINDER_BUILD_ROOT`). Siêu dữ liệu Finder trong thư mục đồng bộ làm `codesign` từ chối app.
  - `./scripts/build.sh [Debug|Release]`: build sạch, kiểm chữ ký. Mặc định Release. Release ký bằng chứng chỉ **Developer ID Application** nếu có trong Keychain (kèm timestamp), không có thì ký ad-hoc; Debug luôn ad-hoc.
  - `./scripts/check.sh`: kiểm chuỗi VI/EN rồi chạy unit test (Swift Testing). Thêm `--ui` để chạy cả UI test (XCTest), cần phiên đồ họa đã đăng nhập và quyền tự động hóa giao diện cho Xcode.
  - `python3 scripts/check-localization.py`: mọi chuỗi trong `VieFinder/Localizable.xcstrings` phải có bản tiếng Việt, không còn chuỗi `stale`.
- Swift 6 strict concurrency và warnings-as-errors đang bật; không thêm thư viện bên ngoài.
- Sau khi thêm/xóa tệp Swift, cập nhật `VieFinder.xcodeproj` qua Xcode; kiểm `plutil -lint VieFinder.xcodeproj/project.pbxproj` và build lại.
- Kiểm thử chỉ dùng thư mục tạm và miền cài đặt riêng; không đụng tài liệu thật của người dùng.

## Chỉ giữ một bản chính thức

Người dùng chốt ngày 25/11/2026 ("chỉ cài bản mới nhất, bản cũ xóa"):

- Bản chạy chính thức duy nhất là `/Applications/VieFinder.app`.
- Build và kiểm tra bản mới trước khi thay bản đang dùng: `./scripts/build.sh Release`, `./scripts/check.sh`, rồi `./scripts/install.sh`.
- `install.sh` thoát VieFinder bình thường (không đóng cưỡng bức), chuyển bản cũ vào Thùng rác (khôi phục được bằng Đưa trở lại), chép bản mới, kiểm chữ ký và so từng tệp, chỉ để `/Applications/VieFinder.app` đăng ký với LaunchServices, rồi xóa DerivedData tạm.
- Không tạo bản sao lưu cài đặt (`Install Backups`). Không tự làm trống Thùng rác.
- `/Applications/CaseFinder.app` và dữ liệu biên dịch mang tên CaseFinder là bản cũ của cùng ứng dụng. Dữ liệu trong container sandbox `com.local.casefinder` là dữ liệu người dùng, luôn giữ.
- Luôn giữ mã nguồn, Git, tài liệu và cài đặt người dùng. Hỏi trước khi xóa bất cứ thứ gì ngoài bản build.

## Ảnh chụp màn hình cho README

- Chỉ chụp bằng dữ liệu mẫu tự tạo, không bao giờ chụp tệp, thư mục hay hồ sơ thật của người dùng.
- Build Debug riêng (DerivedData tạm), mở với `CASEFINDER_UI_TEST_WORKSPACE_ID=<UUID mới>` để hồ sơ, cài đặt và nhật ký nằm trong vùng tách biệt, thêm `CASEFINDER_UI_TEST_APPEARANCE=light` và `-AppleLanguages "(vi)"`.
- Tạo thư mục mẫu tên tiếng Việt (ví dụ `/Users/Shared/VieFinder Demo`), chụp đúng cửa sổ bằng `screencapture -x -o -l<window id>`, lưu JPEG vào `docs/images/` (rộng tối đa 2000 px).
- Xong thì thoát app, chuyển thư mục mẫu và vùng `UITests/<UUID>` trong container vào Thùng rác, xóa bản Debug và gỡ đăng ký LaunchServices của nó.

## Tự động đẩy lên GitHub và chốt build

Người dùng chốt ngày 02/12/2026: mọi chỉnh sửa tự động đẩy lên GitHub; chốt build thì cài bản mới vào `/Applications` (chỉ giữ bản mới nhất) và phát hành DMG mới nhất lên GitHub. Đây là sự đồng ý thường trực, không cần hỏi lại cho từng lần commit, push, merge hay phát hành.

### Mỗi thay đổi: `publish.sh`

Khi xong một thay đổi và `./scripts/check.sh` đạt (với thay đổi mã nguồn), đẩy ngay lên GitHub:

```bash
./scripts/publish.sh -m "<thông điệp commit>" -b <nhánh>
```

Script commit mọi thay đổi (từ chối bản build, DMG, chứng thư, `.env`, `xcuserdata`), rebase lên `origin/main`, push, mở PR (hoặc dùng PR đang mở của nhánh), merge kiểu rebase, chỉ xóa nhánh khi GitHub báo `MERGED`, rồi về `main` mới nhất. Đang ở `main` thì tự tạo nhánh (`-b`, mặc định `auto/<ngày-giờ>`). Không đẩy khi build hoặc kiểm thử đang lỗi.

### Chốt build: `release.sh`

Khi người dùng nói chốt build (hoặc phát hành), từ `main` sạch, đã đẩy hết:

```bash
./scripts/release.sh [-n <điểm-nổi-bật>.md]
```

Script:

1. Tăng `CURRENT_PROJECT_VERSION` thêm 1 nếu số build hiện tại đã có bản phát hành. Đổi `MARKETING_VERSION` thì sửa tay trước, qua `publish.sh`.
2. `build.sh Release` → `check.sh` → `install.sh` (bản cũ vào Thùng rác, chỉ còn `/Applications/VieFinder.app`) → `make-dmg.sh` (DMG cũ trong `~/Library/Developer/VieFinderReleases` vào Thùng rác).
3. Đẩy commit tăng số build qua `publish.sh`, để tag trỏ đúng mã nguồn trên `main`.
4. `gh release create v<phiên bản>-build.<build>` kèm DMG và `.sha256`, đánh dấu `--latest` như ViePreview để trang Releases và `releases/latest` luôn chỉ bản mới nhất. Ghi chú tự sinh từ danh sách commit kể từ bản trước, kèm hướng dẫn mở lần đầu khi DMG chưa notarize (Quyền riêng tư & Bảo mật → **Vẫn mở**, hoặc `xattr -dr com.apple.quarantine /Applications/VieFinder.app`) và SHA-256.

### Notarize (giống ViePreview)

`make-dmg.sh` tự ký DMG, gửi Apple notarize (`xcrun notarytool submit --wait`), staple và kiểm `spctl` khi app ký Developer ID **và** Keychain có hồ sơ notarize `VieFinder` (đổi tên bằng `VIEFINDER_NOTARY_PROFILE`). Thiếu một trong hai thì vẫn phát hành bản ad-hoc kèm cảnh báo. Người dùng tự tạo hồ sơ bằng `xcrun notarytool store-credentials VieFinder --apple-id <apple-id> --team-id <team-id>`; không bao giờ nhập Apple ID, mật khẩu hay khóa API thay người dùng. Máy hiện chỉ có chứng chỉ *Apple Development* (02/12/2026), chưa notarize được.

Cập nhật bảng **Lịch sử phiên bản** trong README qua `publish.sh` trước khi chốt build. Các bản phát hành cũ trên GitHub được giữ làm lịch sử. Không dùng GitHub Actions: build và đóng gói chạy trên máy.

## Git

- Commit, push và merge PR qua `publish.sh`, không cần hỏi (đồng ý thường trực ngày 02/12/2026). Vẫn hỏi trước khi force-push lên `main`, xóa nhánh chưa merge, xóa tag hay bản phát hành.
- Mỗi thay đổi một nhánh từ `main`; merge PR kiểu rebase để lịch sử thẳng; chỉ xóa nhánh đã xác nhận merge.
- Không commit `xcuserdata`, bản build, DMG, chứng thư hay tệp `.env`.
