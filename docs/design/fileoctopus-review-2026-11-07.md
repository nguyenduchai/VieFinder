# Đề xuất giao diện và tính năng CaseFinder

Ngày đối chiếu: **07/11/2026**, Asia/Ho_Chi_Minh. Trạng thái: **người dùng đã duyệt “Hồ sơ & tài liệu” làm mặc định, giữ bốn pane và tìm kiếm tập trung làm bổ trợ; triển khai/kiểm chứng đang thực hiện theo ADR-019 và PROGRESS.md**.

## Căn cứ và phạm vi

Đã đọc trang tính năng, bảng Free/PRO và các hướng dẫn chính thức về duyệt tệp, pane/Workspace, thao tác tệp, Shelf, tìm kiếm, OCR, cloud, SFTP, preview, phím tắt và giới hạn hiện tại của FileOctopus. Đã xem ảnh giao diện chính bốn pane, bảng truyền tệp và hộp thoại tên trùng do nhà phát triển công bố. Đây là đánh giá tài liệu và hình ảnh công khai, không phải kiểm thử bản Pro đã cài.

Trang chủ hiện giới thiệu FileOctopus **1.0.10**. Guide tự ghi rằng mô tả development build; nội dung guide và phần marketing có mức chi tiết khác nhau. Bảng tổng hợp dưới đây kết hợp hai nguồn và giữ nguyên nhãn beta/giới hạn. Không dùng tuyên bố hiệu năng quảng cáo làm mục tiêu hay kết quả đo của CaseFinder. [Trang sản phẩm](https://www.fileoctopus.com/), [phạm vi của guide](https://www.fileoctopus.com/guide/index.html), [giới hạn](https://www.fileoctopus.com/guide/limitations.html).

Đối chiếu CaseFinder dựa trên README, PROGRESS, MainWindow và cây nguồn hiện tại. 139 đầu vào ứng dụng/test/cấu hình khớp bản đã kiểm chứng trước thiết kế. Phases 0–16 vẫn giữ nguyên; lượt UI regression bị chặn bởi XCTest trong công việc trước vẫn chưa hoàn tất. Việc làm mockup không thay đổi trạng thái kiểm thử đó.

## Các quyền lợi bổ sung của PRO và khả năng áp dụng

| Nhóm PRO được công bố | CaseFinder hiện có | Đề xuất |
| --- | --- | --- |
| Tối đa 16 pane; chia lồng nhau | 1/2/4 pane, divider native, điều hướng độc lập | Giữ tối đa 4 trước; thêm tab riêng cho pane và phóng/thu pane. Chia lồng nhau là thay đổi mô hình phiên, cần duyệt riêng. |
| Workspace có tên | Lưu/khôi phục Workspace, nhiều cửa sổ, đường dẫn, lịch sử, layout và chính sách lưu trữ | Đưa bộ chọn Workspace lên thanh công cụ; cải thiện khả năng nhận biết cửa sổ và pane đang nhận lệnh. |
| Saved searches và ghim sidebar | Smart Folders theo Workspace | Giữ truy vấn đã lưu; trình bày rõ phạm vi và điều kiện đang áp dụng trong cửa sổ chính. |
| Thêm tệp vào Shelf | Chưa có khay gom nhiều thư mục | Nên bổ sung khay tham chiếu theo cửa sổ/phiên, không sao chép khi gom; thao tác thực hiện qua engine hiện có sau khi duyệt đích. |
| Xếp hàng và đổi thứ tự Copy/Move | Queue dùng chung, tối đa hai tác vụ độc lập, Cancel/Retry; chưa Pause/Resume | Cải thiện bảng tiến độ trước; Pause/Resume và đổi thứ tự cần bổ sung trạng thái engine, không thể chỉ thêm nút. |
| Tìm nội dung và chữ trong ảnh | OCR cục bộ, chỉ mục trang và tìm nội dung; tìm tên ở công cụ riêng | Hợp nhất cách truy cập và hiển thị kết quả; giữ riêng quyền đọc, nguồn kết quả và hành động lập chỉ mục. |
| Compare Folders và Sync (beta) | So sánh chỉ đọc, metadata và SHA-256 theo yêu cầu | Giữ so sánh chỉ đọc mặc định; sau này cho phép lập kế hoạch sao chép bản thiếu. Sync/Mirror cần một thiết kế và bộ kiểm thử riêng. |
| Chọn bản trùng và chuyển Trash | Tìm trùng theo tên/cỡ hoặc SHA-256, chỉ đọc | Nếu bổ sung dọn trùng: chọn thủ công, kiểm tra lại từng tệp, giữ ít nhất một bản, chặn nguồn Evidence. |
| Kết nối SFTP (beta) | Chưa có client từ xa; có volume/share đã được macOS mount | Để sau. Cần mô hình kết nối, danh tính máy chủ, xác thực, lỗi mạng và kiểm chứng truyền tệp. |
| Copy Google Drive Link | Chưa có thao tác link riêng cho nhà cung cấp | Chỉ xem xét khi nhà cung cấp cung cấp dữ liệu/API phù hợp; không suy ra URL từ tên tệp và không thay đổi quyền chia sẻ. |

Nguồn cho pane/Workspace: [Panes and workspaces](https://www.fileoctopus.com/guide/panes-workspaces.html). Shelf/Saved Search: [Productivity](https://www.fileoctopus.com/guide/productivity.html). Queue/dọn trùng: [File operations](https://www.fileoctopus.com/guide/file-operations.html). Nội dung: [Content and OCR](https://www.fileoctopus.com/guide/content-source.html). Compare: [Compare and sync](https://www.fileoctopus.com/guide/compare-folders.html). SFTP: [Servers](https://www.fileoctopus.com/guide/servers.html). Link: [Cloud storage](https://www.fileoctopus.com/guide/cloud-storage.html). Phân hạng: [Free and PRO](https://www.fileoctopus.com/guide/getting-started.html#trial-free-and-pro).

## Các tính năng dùng chung của bản Free và PRO

PRO bao gồm những phần nền tảng sau, không nên nhầm chúng là chức năng trả phí riêng:

| Nhóm giao diện/chức năng FileOctopus | Khác biệt hoặc hướng áp dụng cho CaseFinder |
| --- | --- |
| Bốn cách xem: biểu tượng, danh sách, cột, Gallery; sắp xếp/nhóm; tùy chọn thư mục | CaseFinder hiện dùng bảng native. Thêm biểu tượng/Gallery có ích với ảnh và PDF; chế độ cột cần điều hướng và selection riêng. Mockup cho đổi cả bốn kiểu để duyệt bố cục. |
| Window tab và pane tab; lịch sử Back/Forward; khôi phục cửa sổ | CaseFinder đã có cửa sổ độc lập và lịch sử pane. Tab là phần mới, cần bảo toàn bookmark, command routing và migration phiên. |
| Location Bar, breadcrumb, gợi ý đường dẫn, Quick Open và Command Palette | Ưu tiên breadcrumb và thanh lệnh chỉ hiển thị lệnh hợp lệ của pane đang chọn. Phím tắt hiện tại không tự đổi. |
| Sidebar tùy chỉnh, nhóm riêng, đổi nhãn shortcut, ẩn thiết bị; tags | Có thể thêm ghim/nhóm/nhãn mà không đổi tên thư mục trên đĩa. Tags native là chỉnh sửa metadata; nguồn Evidence phải bị chặn ghi. |
| Quick Look, preview, Get Info, Open With, Share | CaseFinder đã có Quick Look, Inspector và hash. Cải thiện preview/metadata trong Inspector; giữ tính hash theo yêu cầu. Các Quick Actions làm đổi tệp phải tách khỏi xem trước. |
| Copy/Move/Rename/Duplicate/New Folder/Trash, kéo thả, ZIP và batch rename | Hầu hết đã có trong CaseFinder. Ưu tiên lối vào rõ ràng và preview kế hoạch thay đổi thay vì viết lại service. |
| Merge thư mục có preview, Undo/Redo dùng chung và Undo sau mở lại | CaseFinder chưa có Undo tổng quát hoặc Merge; Undo Batch chỉ nằm trong sheet. Đây là thay đổi engine/journal, cần triển khai riêng và không biến lịch sử tác vụ thành tự động chạy lại. |
| Pause/Resume, tốc độ/thời gian ước lượng, lỗi từng mục và Retry an toàn | CaseFinder đã có byte/tốc độ/Cancel/Retry. Chỉ hiển thị ETA khi đủ dữ liệu; trạng thái chuẩn bị/xác minh không được có phần trăm giả. |
| Tìm tên/path/fuzzy, Spotlight, lọc thư mục, cú pháp và câu tìm kiếm được diễn giải | CaseFinder hiện tìm tên literal/metadata và lưu điều kiện. Có thể thêm lọc tại chỗ và chips; truy vấn tiếng Việt dùng bộ quy tắc, hiển thị rõ cách hiểu và từ không hiểu. |
| iCloud, Google Drive, Dropbox và File Provider; download/remove local download | CaseFinder đã có iCloud và volume ngoài. Nhận diện nhà cung cấp, trạng thái và link riêng cần kiểm chứng qua API công khai; không tự đọc nội dung cloud hoặc vượt chính sách Local Only. |
| Network/SMB đã mount, kết nối qua macOS, USB/thẻ nhớ, trạng thái tháo ổ | CaseFinder đã liệt kê share/volume đã mount. Cần giữ nguyên giới hạn commit an toàn của filesystem, đặc biệt ExFAT; không áp dụng cam kết tương thích của ứng dụng khác cho CaseFinder. |
| Thùng rác/Put Back, AirDrop qua hệ thống, phím Explorer/Total Commander, menu ngữ cảnh tùy chỉnh | Có thể xem xét theo nhu cầu. Tránh mở rộng quyền hệ thống chỉ để làm giao diện giống Finder; không đổi hành vi phím hiện tại nếu chưa được duyệt. |

Nguồn: [Browsing](https://www.fileoctopus.com/guide/browsing.html), [Preview and Info](https://www.fileoctopus.com/guide/preview-info.html), [Operations](https://www.fileoctopus.com/guide/file-operations.html), [Search syntax](https://www.fileoctopus.com/guide/advanced-search.html), [Natural language, gồm tiếng Việt](https://www.fileoctopus.com/guide/natural-language.html), [Index settings](https://www.fileoctopus.com/guide/index-settings.html), [Keyboard](https://www.fileoctopus.com/guide/shortcuts.html).

## Giới hạn của sản phẩm tham khảo cần giữ rõ

FileOctopus công bố Compare và SFTP là beta; không có semantic AI search hay AI đổi tên/sắp xếp. Nội dung/OCR phải được bật cho từng thư mục và bị giới hạn định dạng/dung lượng/trang. Cloud thông qua ứng dụng nhà cung cấp trên máy; không phải một engine sync độc lập. Các phần chưa hoàn thiện hoặc chưa kiểm chứng không được dùng làm tiêu chuẩn nghiệm thu cho CaseFinder. [Giới hạn hiện tại](https://www.fileoctopus.com/guide/limitations.html).

CaseFinder tiếp tục giữ ưu tiên riêng: Evidence Source chỉ đọc trong ứng dụng; Copy as Evidence và kiểm tra SHA-256; công cụ PDF/Archive tạo bản dẫn xuất; lưu trữ Local Only mặc định. Các nhãn “chỉ đọc” không phải tuyên bố write blocker phần cứng.

## Hướng giao diện đề nghị duyệt

### Hồ sơ & tài liệu — đề nghị chọn

Hai pane độc lập, tab riêng của pane, breadcrumb, một Inspector bên phải theo selection. Khay gom và bảng truyền tệp dùng cùng vùng phía dưới để không làm cửa sổ quá chật. Nguồn Evidence có dải trạng thái rõ; đích thao tác luôn được ghi tên. Công cụ PDF, OCR, archive, hash và batch rename vẫn dùng service đã có.

### Rà soát 4 pane

Bố cục 2×2 cho Nguồn, Bản làm việc, Bản quét và Báo cáo. Chỉ pane đang nhận lệnh có vạch nhấn. Có thể phóng pane rồi trở về bố cục; transfer drawer hiển thị công việc đang làm và đang chờ. Không mở rộng lên 16 pane trong đợt đề nghị đầu.

### Tìm kiếm tập trung

Tìm tên/metadata và nội dung/OCR dùng một vùng kết quả, nhưng nguồn kết quả và phạm vi được ghi rõ. Hiển thị trang và đoạn trích khi tìm OCR; Inspector theo kết quả đã chọn. Không tự quét toàn máy hoặc lập chỉ mục ngầm. Bộ lọc/chips phải cho người dùng kiểm tra được cách hiểu truy vấn.

Mockup có dữ liệu hư cấu. Chọn pane, đổi view, tab, Inspector, khay gom, mô phỏng truyền tệp, thanh lệnh và tìm kiếm đều chỉ đổi trạng thái bản xem trước. Hash và trang PDF trong mockup là minh họa, không phải kết quả tính trên tài liệu thật. Không có thao tác file/network trong mockup.

Đã kiểm tra trực quan giao diện sáng và tối, ba phương án ở chiều rộng hẹp 320 px không tràn ngang, và bố cục desktop 1024 px. Đã thử chuyển pane/Inspector, chặn đích nguồn, khay gom và duyệt sao chép mô phỏng, pause, phóng/thu pane, lọc lệnh, hộp thoại đối chiếu, Gallery và kết quả OCR mẫu. Đây là kiểm tra mockup, không thay thế build hoặc XCTest của ứng dụng native. Bằng chứng kiểm tra gọn nằm trong ignored `build/design-review-20261107/checks.json`.

## Gói triển khai nên tách sau khi duyệt

1. **Giao diện và lối vào công cụ:** toolbar, breadcrumb, active pane, Inspector, drawer, menu lệnh nhanh. Giữ nguyên API nghiệp vụ và phím tắt đang dùng.
2. **Điều hướng và gom tệp:** tab trong pane, phóng pane, ghim/nhóm sidebar, Shelf. Có migration phiên và kiểm thử bookmark/ownership.
3. **Tìm kiếm tích hợp và cách xem:** kết quả tại cửa sổ chính, chips, OCR snippet/page, biểu tượng và Gallery; parser tiếng Việt/Column view được chốt phạm vi riêng.
4. **Thay đổi thao tác dữ liệu:** Pause/Resume, xếp lại queue, Merge, Undo tổng quát, dọn trùng, kế hoạch sao chép từ Compare. Mỗi phần có thiết kế an toàn và kiểm thử riêng.
5. **Tích hợp từ xa/nhà cung cấp:** File Provider và SFTP khi có nhu cầu cụ thể; không nằm trong đợt giao diện đầu.

Đây là thứ tự đề nghị ban đầu, không phải các phase được thêm vào MASTER_SPEC. Người dùng sau đó đã duyệt giao diện “Hồ sơ & tài liệu”, bốn pane và tìm kiếm tập trung; phạm vi triển khai cụ thể và giới hạn nằm trong ADR-019. Bước thiết kế/mockup ban đầu không thay đổi app bundle, entitlements, Workspace archive hay bản cài trong `/Applications`; trạng thái triển khai sau duyệt được ghi riêng trong PROGRESS.md.
