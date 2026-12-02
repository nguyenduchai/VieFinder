# Hướng dẫn sử dụng VieFinder

Hướng dẫn này dùng tên lệnh của giao diện tiếng Việt; tên tiếng Anh tương ứng để trong ngoặc khi cần. Đổi ngôn ngữ tại **Cài đặt › Chung › Ngôn ngữ giao diện** (áp dụng ở lần mở sau).

## 1. Cửa sổ chính

- **Thanh bên** (`⌃⌘S`): Hồ sơ, Mục ưa thích (Desktop, Documents, Downloads), Nguồn chứng cứ, Vị trí (iCloud Drive và các ổ đang gắn, có thanh dung lượng và nút Tháo). Cuối thanh bên là nút chính sách lưu trữ của hồ sơ đang mở.
- **Các khung duyệt**: một, hai hoặc bốn khung. Mỗi khung có huy hiệu số, nút Quay lại/Tiến tới, menu thư mục, ô đường dẫn và nút lọc.
- **Thông tin** (`⌘I`) ở bên phải: xem trước tệp đang chọn và thuộc tính.
- **Ngăn dưới**: Khay tệp, Chuyển tệp và Nhật ký. Khi không có gì để hiện, ngăn thu lại thành một dòng.

Trên macOS 26, thanh công cụ và các nút điều hướng dùng chất liệu Liquid Glass; macOS 14–15 dùng giao diện mờ đục với cùng bố cục.

## 2. Mở và duyệt thư mục

- **Tệp › Mở thư mục…** (`⌘⇧O`) rồi chọn thư mục trong hộp thoại của macOS. VieFinder chạy trong sandbox: lần đầu vào một nơi chưa được cấp quyền, hộp thoại chọn thư mục sẽ mở đúng nơi đó để bạn xác nhận.
- Nhấp đúp thư mục để vào trong; nhấp đúp tệp để mở bằng ứng dụng mặc định (**Tệp › Mở**, `⌘O`).
- Thanh đường dẫn hiện ba cấp thư mục cuối; bấm một cấp để quay về. Bấm vào khoảng trống để gõ đường dẫn (`/…`, `~/…`, `file://…`) rồi nhấn Return.
- **Đi › Đi tới thư mục…** (`⌘⇧G`) gợi ý thư mục đã ghé, Mục ưa thích và các ổ đĩa; tìm không phân biệt dấu, ↑↓ để chọn, Tab để điền.
- Quay lại `⌘[`, Tiến tới `⌘]`, Thư mục chứa `⌘↑`, Làm mới `⌘R`.
- **Xem › Lọc thư mục hiện tại** (`⌥⌘F`): lọc theo tên khi gõ, không phân biệt hoa thường và dấu. Chỉ lọc trong thư mục đang mở, không tìm vào thư mục con.
- **Xem › Kiểu xem**: Danh sách, Biểu tượng hoặc Cột. **Xem › Cột hiển thị** (hoặc chuột phải vào tiêu đề bảng) chọn các cột Kích thước, Loại, Ngày sửa, Ngày tạo, Ngày thêm và iCloud.
- Khung tự làm mới khi tệp trong thư mục được thêm, xóa, đổi tên hay đổi trạng thái iCloud, và vẫn giữ mục đang chọn.

## 3. Nhiều khung

- **Xem › Một khung** (`⌘1`), **Chia đôi trái/phải** (`⌘2`), **Chia đôi trên/dưới** (`⌘⇧2`), **Bốn khung** (`⌘4`). Kéo đường chia để đổi kích thước.
- **Phóng to khung đang làm việc** / **Khôi phục bố cục khung** (`⌘⇧↩`).
- Bấm vào một khung hoặc huy hiệu số để chọn khung đó; `⌃⇥` / `⌃⇧⇥` chuyển khung. Khung đang làm việc có vạch màu nhấn ở cạnh trên.
- Mỗi khung giữ thư mục, lịch sử, lựa chọn và kiểu xem riêng, kể cả khung đang bị ẩn bởi bố cục hiện tại.

## 4. Thao tác với tệp

Chọn tệp rồi dùng menu chuột phải hoặc menu Tệp/Sửa:

- **Sao chép đến…**, **Di chuyển đến…**: chọn đích bằng hộp thoại thư mục.
- **Sửa › Sao chép / Cắt / Dán** (`⌘C`, `⌘X`, `⌘V`) khi bảng tệp đang được chọn. Cắt không đổi gì cho tới khi Dán.
- **Đổi tên…**, **Nhân bản** (`⌘D`), **Thư mục mới…** (`⌘⇧N`), **Chuyển vào Thùng rác…** (luôn hỏi xác nhận).
- **Kéo thả** giữa các khung hoặc vào một thư mục. Cùng ổ đĩa mặc định là Di chuyển, khác ổ là Sao chép; giữ Option để Sao chép.
- **Trùng tên**: Thay thế, Giữ cả hai (mặc định) hoặc Bỏ qua, có tùy chọn áp dụng cho cả lô. Mục bị thay thế được chuyển vào Thùng rác, không bị xóa hẳn.

### Hàng đợi chuyển tệp

Sao chép, di chuyển, nhân bản, dán và kéo thả đều vào hàng đợi chung (**Xem › Hiện hàng đợi chuyển tệp**). Tối đa hai tác vụ chạy cùng lúc, hiện số byte thật và tốc độ. Có **Huỷ chuyển tệp**, **Thử lại** và **Xoá mục đã xong**. Lịch sử hàng đợi chỉ giữ trong phiên.

### Khay tệp

Gom tệp từ nhiều thư mục vào Khay (tối đa 1.000 mục mỗi cửa sổ), chọn khung đích rồi **Sao chép vào khung đang làm việc…** hoặc **Di chuyển vào khung đang làm việc…**. Khay chỉ giữ tham chiếu, không đụng tệp gốc, và không lưu qua lần mở sau.

### Đổi tên hàng loạt

**Tệp › Đổi tên hàng loạt…** với các mục cùng thư mục: tiền tố/hậu tố, tìm và thay, giữ tên gốc, ngày và bộ đếm. Xem trước đầy đủ; không đổi gì cho tới khi bấm **Áp dụng**. **Hoàn tác lô** dùng được khi hộp thoại còn mở.

### Nhật ký thao tác và Hoàn tác

Mọi thao tác đổi tên, di chuyển, sao chép, nhân bản, tạo thư mục, chuyển vào Thùng rác và sao chép làm chứng cứ được ghi vào nhật ký trên máy. Xem ở thẻ **Nhật ký** của ngăn dưới hoặc **Sửa › Nhật ký thao tác…** (`⌥⌘L`), có lọc và xuất CSV.

**Sửa › Hoàn tác / Làm lại** (`⌘Z` / `⇧⌘Z`) áp dụng cho 50 thao tác gần nhất trong 7 ngày. Trước khi hoàn tác, VieFinder kiểm tra từng mục (danh tính, kích thước, ngày sửa, tên gốc còn trống); mục đã bị đổi được để nguyên, không ghi đè gì. Sao chép làm chứng cứ và thao tác đã thay thế một mục có sẵn không được hoàn tác tự động.

## 5. Xem nhanh, Thông tin và mã băm

- **Space** hoặc **Tệp › Xem nhanh** mở Quick Look của macOS.
- **Thông tin** (`⌘I`) hiện thuộc tính chung và hệ thống tệp; ảnh có kích thước, EXIF, GPS; tệp đa phương tiện có thông tin track; PDF có số trang.
- Chọn một tệp thường rồi bấm **Tính** trong Thông tin để tính SHA-256; **Sao chép mã băm** để chép kết quả. Chỉ tính khi bạn bấm, có thể hủy giữa chừng.

## 6. Tìm kiếm và Lệnh nhanh

- **Công cụ › Tìm kiếm** (`⌘F`): tìm theo tên, phần mở rộng, loại, kích thước và ngày sửa, trong các thư mục đang mở của hồ sơ hoặc chỉ thư mục hiện tại. Chỉ đọc siêu dữ liệu, không đọc nội dung tệp. **Hiện trong khung** mở thư mục chứa kết quả.
- **Công cụ › Lệnh…** (`⌃⌘P`): gõ một phần tên để nhảy tới hồ sơ, thư mục vừa ghé, khung đang mở, Mục ưa thích hoặc lệnh. Bắt đầu bằng `>` để chỉ liệt kê lệnh.

## 7. Hồ sơ (Workspace) và cửa sổ

- **Hồ sơ › Hồ sơ mới…** (`⌘⌥N`) hoặc nút ＋ trên thanh bên. Mỗi hồ sơ nhớ bố cục, thư mục, lịch sử, khung đang làm việc và tỉ lệ chia khung.
- **Tệp › Cửa sổ mới** (`⌘N`) và **Hồ sơ › Mở hồ sơ trong cửa sổ mới**: mỗi hồ sơ mở được trong một cửa sổ. **Tệp › Hiện cửa sổ chính** (`⌘0`) đưa cửa sổ gần nhất lên trước.
- Thoát bình thường sẽ lưu mọi cửa sổ; lần mở sau khôi phục đúng hồ sơ, vị trí và kích thước cửa sổ. Xóa hồ sơ chỉ xóa trạng thái đã lưu, tệp trên đĩa giữ nguyên.

### Chính sách lưu trữ

Mỗi hồ sơ có một chính sách, kiểm tra trước mọi thao tác ghi (kể cả Dán và kéo thả):

| Chính sách | Cho phép ghi vào |
|---|---|
| **Chỉ lưu cục bộ** (mặc định) | Thư mục trên máy và ổ ngoài; chặn vị trí đám mây nhận diện được |
| **Cho phép iCloud** | Như trên, thêm iCloud Drive; chặn dịch vụ đám mây khác |
| **Unrestricted** | Mọi nơi macOS cho phép; bảo vệ chứng cứ vẫn áp dụng |

Đổi chính sách ở nút cuối thanh bên hoặc **Hồ sơ › Chính sách lưu trữ**. Chính sách không cấp thêm quyền truy cập nào của macOS. Chi tiết: [storage-policy.md](storage-policy.md).

## 8. Chế độ chứng cứ

- **Tệp › Đánh dấu thư mục hiện tại là nguồn chứng cứ**: trong VieFinder, nguồn này chỉ đọc. Đổi tên, xóa, di chuyển và ghi vào nguồn đều bị chặn; các mục có huy hiệu khóa.
- **Sao chép làm chứng cứ…** chép ra nơi khác và đối chiếu SHA-256, rồi xuất báo cáo TXT/CSV.
- Gỡ bảo vệ từng nguồn trong **Tệp › Nguồn chứng cứ**, có xác nhận.

Đây là bảo vệ ở mức ứng dụng, không phải thiết bị chặn ghi phần cứng hay bằng chứng pháp lý. Chi tiết: [evidence-mode.md](evidence-mode.md).

## 9. iCloud Drive và ổ ngoài

- iCloud Drive và các ổ đang gắn nằm trong mục **Vị trí** của thanh bên; ổ tháo rời có nút **Tháo**.
- Cột iCloud hiện trạng thái: chỉ trên đám mây (bấm để tải), đang tải xuống, đang tải lên, đã đồng bộ, chờ cập nhật, lỗi đồng bộ. **Tệp › Tải từ iCloud** yêu cầu macOS tải tệp về.
- Khi một ổ bị rút, khung liên quan hiện **Ổ đã ngắt kết nối** và giữ đường dẫn. Cắm lại rồi bấm **Thử lại**.
- Ổ ExFAT không hỗ trợ thao tác đổi tên độc quyền mà VieFinder dùng để ghi an toàn, nên sao chép vào ExFAT có thể báo lỗi; VieFinder dừng an toàn và giữ nguyên tệp gốc. Ổ APFS hoạt động đầy đủ.

## 10. Cài đặt

**VieFinder › Cài đặt…** (`⌘,`) có bốn mục: **Chung**, **Giao diện**, **Thao tác tệp**, **Lưu trữ**. Các giá trị mặc định chỉ áp dụng cho hồ sơ và khung tạo mới. Xem [settings.md](settings.md).

## 11. Quyền riêng tư

Mọi xử lý chạy trên máy. VieFinder không có tài khoản, không telemetry và không gửi dữ liệu ra ngoài. Nhật ký chẩn đoán chỉ ghi vào unified log của macOS:

```bash
log stream --predicate 'subsystem == "com.local.casefinder"'
```
