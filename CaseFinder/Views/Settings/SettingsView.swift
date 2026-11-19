import SwiftUI

/// Native grouped Settings. Preferences and index IO remain in the service layer.
struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(SettingsSection.allCases, selection: $viewModel.section) { section in
                    Label(section.title, systemImage: section.symbol)
                        .tag(section).accessibilityIdentifier("settingsSection-" + section.rawValue)
                }.listStyle(.sidebar).frame(width: 196).accessibilityIdentifier("settingsCategories")
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    Text((viewModel.section ?? .general).title).font(.title2.weight(.medium))
                        .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 4)
                    Form {
                        switch viewModel.section ?? .general {
                        case .general: general
                        case .appearance: appearance
                        case .operations: operations
                        case .storage: storage
                        case .search: search
                        case .shortcuts: shortcuts
                        case .diagnostics: diagnostics
                        }
                    }.formStyle(.grouped).toggleStyle(.checkbox)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Divider()
            Text("Thay đổi được lưu trên máy Mac này.").font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
        }.frame(width: 760, height: 730).accessibilityIdentifier("caseFinderSettings")
            .sheet(isPresented: $viewModel.showsIndexManager) { indexManager }
    }

    private var general: some View {
        Group {
            Section {
                Toggle("Khôi phục phiên gần nhất", isOn: $viewModel.restorePreviousSession)
                    .accessibilityIdentifier("restorePreviousSession")
                hint("Bật: mở lại cửa sổ và Workspace đã lưu. Tắt: lần mở ứng dụng tiếp theo tạo một Workspace trống; các Workspace cũ vẫn được giữ trong danh sách.")
            } header: { Text("Khi mở CaseFinder") }
            Section {
                Picker("Bố cục mặc định", selection: $viewModel.defaultLayout) {
                    Text("Hồ sơ & tài liệu · 2 pane").tag(PaneLayout.verticalSplit)
                    Text("Một pane").tag(PaneLayout.onePane)
                    Text("Hai pane trên / dưới").tag(PaneLayout.horizontalSplit)
                    Text("Đối chiếu · 4 pane").tag(PaneLayout.quad)
                }.accessibilityIdentifier("defaultWorkspaceLayout")
                layoutPreview
                Toggle("Hiện Inspector", isOn: $viewModel.defaultInspectorVisible).accessibilityIdentifier("defaultInspectorVisible")
                Toggle("Hiện Khay tệp · File Shelf", isOn: $viewModel.defaultShelfVisible).accessibilityIdentifier("defaultShelfVisible")
            } header: { Text("Workspace mới") } footer: {
                Text("Chỉ áp dụng khi tạo Workspace mới. Workspace đã lưu giữ nguyên bố cục, tab và chính sách riêng.")
            }
        }
    }

    private var appearance: some View {
        Group {
            Section("Giao diện") {
                Picker("Chế độ", selection: $viewModel.appearance) {
                    ForEach(ApplicationAppearance.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("applicationAppearance")
            }
            Section {
                Picker("Kiểu xem mặc định", selection: $viewModel.defaultViewMode) {
                    Text("Danh sách").tag(BrowserViewMode.list)
                    Text("Biểu tượng").tag(BrowserViewMode.icons)
                    Text("Cột").tag(BrowserViewMode.columns)
                    Text("Bộ sưu tập").tag(BrowserViewMode.gallery)
                }.accessibilityIdentifier("defaultBrowserViewMode")
                Toggle("Hiện tệp ẩn", isOn: $viewModel.defaultShowHiddenFiles).accessibilityIdentifier("defaultShowHiddenFiles")
                hint("Bao gồm tệp có tên bắt đầu bằng dấu chấm. Tab mới nhận mặc định này; tab đã lưu giữ kiểu xem và tùy chọn tệp ẩn riêng.")
            } header: { Text("Tab mới") }
            Section("Xem trước tệp") {
                LabeledContent("Quick Look & Inspector", value: "Hiện có")
                hint("Xem tệp đã có trên máy. Chọn Download from iCloud khi cần tải tệp; macOS quản lý việc tải và đồng bộ.")
            }
        }
    }

    private var operations: some View {
        Group {
            Section {
                Toggle("Đối chiếu hash sau sao chép thường", isOn: $viewModel.verifyRegularCopies).accessibilityIdentifier("verifyRegularCopies")
                hint("Đọc lại tệp thường khi Copy hoặc Duplicate. Thư mục, gói và liên kết giữ quy trình sao chép hiện có; nội dung cây thư mục không được xác minh bằng tùy chọn này.")
                Picker("Thuật toán hash mặc định", selection: $viewModel.defaultHashAlgorithm) {
                    ForEach(HashAlgorithm.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("defaultHashAlgorithm")
                if viewModel.defaultHashAlgorithm == .md5 {
                    hint("MD5 chỉ dành cho đối chiếu tương thích. Dùng SHA-256 cho kiểm tra toàn vẹn chính.")
                }
                hint("Áp dụng cho phần Hash mới mở và tác vụ sao chép mới gửi vào hàng đợi. Copy as Evidence luôn dùng quy trình SHA-256 riêng.")
            } header: { Text("Sao chép & Hash") }
            Section("Quy tắc đang áp dụng") {
                LabeledContent("Đưa vào Thùng rác", value: "Luôn xác nhận")
                LabeledContent("Xung đột tên tệp", value: "Xem lại từng thao tác")
                LabeledContent("Transfer Queue", value: "Tối đa \(viewModel.maximumConcurrentTransfers) tác vụ độc lập")
            }
            Section("Nguồn chứng cứ") {
                Label("Bảo vệ theo từng nguồn", systemImage: "lock.shield")
                hint("Evidence chặn Rename, Delete, Move nguồn và ghi vào nguồn trong CaseFinder. Đánh dấu bằng Mark Current Folder as Evidence Source; gỡ từng nguồn trong File → Evidence Sources, có xác nhận.")
                hint("Đây là bảo vệ ở cấp ứng dụng; các ứng dụng khác và hệ thống vẫn hoạt động theo quyền macOS.")
            }
        }
    }

    private var storage: some View {
        Group {
            Section {
                Picker("Workspace mới", selection: $viewModel.defaultStoragePolicy) {
                    ForEach(StoragePolicy.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("defaultStoragePolicy")
                hint(storageExplanation)
            } header: { Text("Chính sách lưu trữ mặc định") } footer: {
                Text("Workspace đã lưu tiếp tục dùng chính sách riêng. Đổi chính sách của Workspace đang dùng tại Workspace → Storage Policy.")
            }
            Section("Quyền truy cập & iCloud") {
                Label("Cấp quyền theo thư mục", systemImage: "folder.badge.person.crop")
                hint("Chọn Open Folder… và xác nhận thư mục trong hộp thoại macOS. Quyền ghi được kiểm tra khi thực hiện thao tác; chính sách lưu trữ không tự cấp quyền.")
                Label("iCloud & ổ ngoài", systemImage: "externaldrive")
                hint("iCloud do macOS đồng bộ. Dùng Download from iCloud để yêu cầu tải tệp. Ổ ngoài được truy cập qua quyền bạn cấp; có thể cần chọn lại khi mất kết nối.")
            }
        }
    }

    private var search: some View {
        Group {
            Section("Tìm kiếm tập trung · ⌃⌘F") {
                Picker("Chế độ mở mặc định", selection: $viewModel.defaultSearchMode) {
                    Text("Tên & thông tin tệp").tag(WorkspaceSearchMode.filenames)
                    Text("Văn bản & OCR đã lập chỉ mục").tag(WorkspaceSearchMode.indexedText)
                }.accessibilityIdentifier("defaultSearchMode")
                hint("Chế độ văn bản đọc chỉ mục cục bộ của Workspace. Mở tìm kiếm chỉ chuẩn bị công cụ; bấm Search để chạy.")
            }
            Section("Nhận dạng văn bản") {
                Label("OCR trên máy Mac", systemImage: "text.viewfinder")
                hint("Bạn chọn tài liệu và ngôn ngữ trong OCR & Indexed Text trước khi chạy. Văn bản nhận dạng lưu riêng, giữ nguyên tài liệu nguồn.")
                HStack {
                    Text("Chỉ mục theo Workspace")
                    Spacer()
                    Button("Quản lý…") { viewModel.openIndexManager() }
                        .disabled(!viewModel.canOpenIndexManager)
                        .help("Hoàn tất các thao tác hoặc hộp thoại đang mở để quản lý chỉ mục.")
                        .accessibilityIdentifier("manageOCRIndexes")
                }
            }
        }
    }

    private var shortcuts: some View {
        Section {
            shortcut("Tìm kiếm tập trung", "⌃ ⌘ F")
            shortcut("Tìm tên tệp nâng cao", "⌘ F")
            shortcut("Bảng lệnh", "⌃ ⌘ P")
            shortcut("Mở tab trong pane", "⌘ T")
            shortcut("Đóng tab trong pane", "⌃ ⌘ W")
            shortcut("Hiện / ẩn Inspector", "⌘ I")
            shortcut("Phóng pane / khôi phục", "⇧ ⌘ ↵")
            shortcut("Bố cục bốn pane", "⌘ 4")
            shortcut("Chuyển pane kế tiếp", "⌃ ⇥")
        } header: { Text("Các lệnh hiện có") } footer: { Text("Phím tắt hiển thị để tra cứu. Tên lệnh tương ứng nằm trong menu của ứng dụng.") }
    }

    private var diagnostics: some View {
        Group {
            Section("Nhật ký cục bộ") {
                Picker("Mức ghi log", selection: $viewModel.loggingLevel) {
                    ForEach(LoggingLevel.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("loggingLevelPicker")
                hint("Chẩn đoán được lưu trên máy Mac này qua Apple Unified Logging. Off dừng ghi log chẩn đoán mới; nhật ký thao tác và chứng cứ được quản lý bởi từng quy trình.")
            }
            Section("Quyền riêng tư") {
                Label("Xử lý cục bộ", systemImage: "laptopcomputer")
                hint("OCR, hash và công cụ tài liệu chạy trên máy. CaseFinder không tự gửi log hoặc nội dung tài liệu đi.")
            }
        }
    }

    private var layoutPreview: some View {
        VStack(spacing: 3) {
            HStack(alignment: .top, spacing: 3) {
                VStack(spacing: 3) {
                    if viewModel.defaultLayout == .quad {
                        HStack(spacing: 3) { sample("Pane 1"); sample("Pane 2") }
                        HStack(spacing: 3) { sample("Pane 3"); sample("Pane 4") }
                    } else if viewModel.defaultLayout == .horizontalSplit {
                        sample("Pane 1"); sample("Pane 2")
                    } else {
                        HStack(spacing: 3) {
                            sample("Pane 1")
                            if viewModel.defaultLayout == .verticalSplit { sample("Pane 2") }
                        }
                    }
                }
                if viewModel.defaultInspectorVisible { sample("Inspector").frame(width: 100) }
            }
            if viewModel.defaultShelfVisible { sample("Khay tệp · File Shelf").frame(height: 23) }
        }.frame(height: 110).padding(.vertical, 4).accessibilityElement(children: .ignore)
            .accessibilityLabel("Xem trước bố cục")
            .accessibilityValue("\(viewModel.defaultLayout.paneCount) pane; Inspector \(viewModel.defaultInspectorVisible ? "bật" : "tắt"); Khay tệp \(viewModel.defaultShelfVisible ? "bật" : "tắt")")
            .accessibilityIdentifier("settingsLayoutPreview")
    }
    private func sample(_ title: String) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary).padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
    }
    private var storageExplanation: String {
        switch viewModel.defaultStoragePolicy {
        case .localOnly: "Cho phép ghi vào thư mục cục bộ và ổ ngoài. Chặn ghi vào vị trí cloud đã nhận diện."
        case .iCloudAllowed: "Cho phép ghi vào thư mục cục bộ, ổ ngoài và iCloud. Chặn ghi vào cloud khác đã nhận diện."
        case .unrestricted: "Cho phép ghi vào các vị trí được macOS cấp quyền. Quy tắc bảo vệ Evidence tiếp tục được áp dụng."
        }
    }
    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func shortcut(_ title: String, _ keys: String) -> some View {
        LabeledContent { Text(keys).monospaced() } label: { Text(title) }
    }

    private var indexManager: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Chỉ mục OCR").font(.title2)
            Picker("Workspace", selection: $viewModel.selectedIndexWorkspaceID) {
                ForEach(viewModel.workspaces) { Text($0.name).tag(Optional($0.id)) }
            }.disabled(viewModel.isClearingIndex || viewModel.showsIndexClearConfirmation)
                .accessibilityIdentifier("settingsIndexWorkspace")
            if viewModel.isLoadingIndex { ProgressView("Đang đọc chỉ mục…").controlSize(.small) }
            else {
                Text("\(viewModel.indexedDocuments.count) tài liệu · \(viewModel.indexedDocuments.reduce(0) { $0 + $1.pageCount }) trang / khung ảnh")
                    .accessibilityIdentifier("settingsIndexSummary")
            }
            List(viewModel.indexedDocuments, id: \.source.key) { document in
                LabeledContent(document.source.url.lastPathComponent, value: "\(document.pageCount) trang")
            }.accessibilityIdentifier("settingsIndexDocuments")
            if let message = viewModel.indexMessage {
                Text(message).font(.callout).textSelection(.enabled).accessibilityIdentifier("settingsIndexMessage")
            }
            hint("Xóa chỉ mục chỉ xóa văn bản và ánh xạ OCR cục bộ của Workspace được chọn. Tài liệu nguồn được giữ nguyên; có thể lập chỉ mục lại từ công cụ OCR.")
            HStack {
                Button("Xóa chỉ mục…", role: .destructive) { viewModel.requestIndexClear() }
                    .disabled(!viewModel.canManageIndex).accessibilityIdentifier("settingsClearIndex")
                Spacer()
                Button("Xong") { viewModel.showsIndexManager = false }
                    .disabled(viewModel.isClearingIndex || viewModel.showsIndexClearConfirmation)
                    .keyboardShortcut(.cancelAction).accessibilityIdentifier("settingsIndexDone")
            }
        }.padding(22).frame(width: 560, height: 500)
            .task(id: viewModel.selectedIndexWorkspaceID) { await viewModel.loadIndex() }
            .interactiveDismissDisabled(viewModel.isClearingIndex || viewModel.showsIndexClearConfirmation)
            .onDisappear { viewModel.cancelIndexClear() }
            .onChange(of: viewModel.showsIndexClearConfirmation) { _, shown in
                if !shown { viewModel.cancelIndexClear() }
            }
            .alert("Xóa chỉ mục OCR?", isPresented: $viewModel.showsIndexClearConfirmation) {
                Button("Hủy", role: .cancel) { viewModel.cancelIndexClear() }
                Button("Xóa chỉ mục", role: .destructive) { viewModel.confirmIndexClear() }
            } message: {
                Text("Xóa văn bản OCR đã lưu của “\(viewModel.indexClearCandidate?.name ?? "")”. Tài liệu nguồn được giữ nguyên.")
            }
    }
}
