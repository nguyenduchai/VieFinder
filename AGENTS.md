# VieFinder — quy ước làm việc

Kho GitHub: `https://github.com/nguyenduchai/VieFinder`. Bản sao làm việc nằm ở `~/Developer/VieFinder`, ngoài iCloud Documents. Ứng dụng đổi tên từ CaseFinder thành VieFinder ngày 19/11/2026; bundle ID giữ `com.local.casefinder` để Workspace, quyền thư mục, Evidence Source và cài đặt cũ tiếp tục dùng được.

## Build và kiểm thử

- **Dọn trước mỗi lần build** (người dùng chốt 19/11/2026): không build chồng lên bản cũ. Các script tự xóa DerivedData trước khi build.
- Mọi bản build nằm ngoài repo và ngoài thư mục đồng bộ iCloud, mặc định `$TMPDIR/VieFinderBuild` (đổi bằng `VIEFINDER_BUILD_ROOT`). Siêu dữ liệu Finder trong thư mục đồng bộ làm `codesign` từ chối app.
  - `./scripts/build.sh [Debug|Release]`: build sạch, ký ad-hoc, kiểm chữ ký. Mặc định Release.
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

## Phát hành DMG trên GitHub

Bản phát hành là DMG gắn vào **GitHub Releases** của `nguyenduchai/VieFinder`, kèm tệp `.sha256`, ký ad-hoc, chưa notarize. Không dùng GitHub Actions: build và đóng gói chạy trên máy.

1. Tăng `CURRENT_PROJECT_VERSION` (và `MARKETING_VERSION` khi đổi phiên bản) trong target VieFinder; cập nhật bảng **Lịch sử phiên bản** trong README.
2. `./scripts/build.sh Release`, `./scripts/check.sh`, `./scripts/install.sh`.
3. `./scripts/make-dmg.sh`: tạo `VieFinder-<phiên bản>-<build>.dmg` từ `/Applications/VieFinder.app` vào `~/Library/Developer/VieFinderReleases`, kiểm `hdiutil verify`, chữ ký, so từng byte với bản cài, lối tắt Applications, ghi `.sha256` và chuyển DMG cũ vào Thùng rác.
4. Chỉ phát hành khi mã nguồn đã commit và đẩy lên `origin`, và người dùng đồng ý:

   ```bash
   gh release create v<phiên bản>-build.<build> <dmg> <dmg>.sha256 \
     --repo nguyenduchai/VieFinder --title "VieFinder <phiên bản> (build <build>)" --notes-file <ghi-chú>.md --prerelease
   ```

   Bản ad-hoc luôn đánh dấu `--prerelease`. Ghi chú phát hành phải giữ hướng dẫn mở lần đầu (Quyền riêng tư & Bảo mật → **Vẫn mở**, hoặc `xattr -dr com.apple.quarantine /Applications/VieFinder.app`).

## Git

- Không commit, push, mở hay merge PR khi người dùng chưa đồng ý.
- Tạo nhánh từ `main` cho mỗi thay đổi; merge PR kiểu rebase để lịch sử thẳng; chỉ xóa nhánh đã xác nhận merge.
- Không commit `xcuserdata`, bản build, DMG, chứng thư hay tệp `.env`.
