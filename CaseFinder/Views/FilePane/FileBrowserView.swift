import SwiftUI

struct FileBrowserView: View {
    @Bindable var browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    var activate: () -> Void = {}
    var focusRequest = 0
    var isActive = true
    var viewMode: BrowserViewMode = .list
    /// Pane-owned controls placed on the same row as the path field, so each
    /// pane has one navigation row instead of separate title, breadcrumb and path rows.
    var leading: AnyView = AnyView(EmptyView())
    var trailing: AnyView = AnyView(EmptyView())
    @FocusState private var pathFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            navigationRow
            Divider()

            if let current = browser.currentURL, operations.evidence.source(containing: current) != nil {
                Label("EVIDENCE — READ ONLY", systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.yellow.opacity(0.18), in: Capsule())
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .help("CaseFinder blocks changes to this source. App-level protection is not a hardware write blocker.")
                    .accessibilityIdentifier("evidenceReadOnly")
                Divider()
            }
            if let failure = browser.failure {
                VStack(alignment: .leading, spacing: 8) {
                    Label(failure.title, systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(failure.reason).textSelection(.enabled)
                    HStack {
                        Button("Choose Folder…") { activate(); Task { await browser.chooseFolder(startingAt: failure.url) } }
                            .disabled(!browser.canChooseFolder)
                        if browser.canRetryLocation {
                            Button("Retry") { activate(); Task { await browser.retryLocation() } }
                                .disabled(operations.navigationLocked || browser.isLoading)
                                .accessibilityIdentifier("retryLocation")
                        }
                        Button("Dismiss") { activate(); browser.failure = nil }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .accessibilityIdentifier("browserError")
                Divider()
            }

            if let message = browser.cloudMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    .accessibilityIdentifier("cloudMessage")
            }
            ZStack {
                if browser.currentURL == nil {
                    ContentUnavailableView {
                        Label("Choose a folder", systemImage: "folder")
                    } description: {
                        Text("Open a folder or choose a favorite to start browsing.")
                    } actions: {
                        Button("Open Folder…") { activate(); Task { await browser.chooseFolder() } }
                            .disabled(!browser.canChooseFolder)
                            .accessibilityIdentifier("openFolderButton")
                    }
                } else {
                    fileContent
                        .disabled(browser.isLoading || operations.isBusy)
                    if browser.items.isEmpty && !browser.isLoading && browser.unavailableVolumeURL == nil {
                        ContentUnavailableView("Folder is empty", systemImage: "folder", description: Text("No visible items in this folder."))
                            .allowsHitTesting(false)
                    }
                }
                if browser.isLoading {
                    ProgressView("Loading folder…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityIdentifier("folderLoading")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if browser.unavailableVolumeURL != nil {
                    ContentUnavailableView("Volume disconnected", systemImage: "externaldrive.badge.exclamationmark",
                                           description: Text("Reconnect the volume, refresh Storage, then Retry."))
                        .allowsHitTesting(false)
                }
            }
            Divider()
            if operations.verificationStage != nil || !operations.verificationRecords.isEmpty {
                VerificationView(operations: operations)
                Divider()
            }
            if browser.currentURL != nil || operations.isBusy || !operations.status.isEmpty || !operations.dropPreview.isEmpty {
                HStack {
                    if browser.currentURL != nil { Text("\(browser.items.count) items") }
                    Spacer()
                    if operations.isBusy { ProgressView().controlSize(.small) }
                    Text(operations.dropPreview.isEmpty ? operations.status : operations.dropPreview)
                        .lineLimit(2).accessibilityIdentifier("operationStatus")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
            }
        }
        .onChange(of: focusRequest) { _, _ in
            if isActive, browser.currentURL == nil { pathFocused = true }
        }
        .onAppear { if isActive, browser.currentURL == nil { pathFocused = true } }
        .modifier(FileOperationDialogs(operations: operations))
        .task {
            while !Task.isCancelled {
                await browser.refreshCloudStates()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }

    private var navigationRow: some View {
        HStack(spacing: 6) {
            leading
                .padding(.horizontal, CaseGlass.isAvailable ? 4 : 0).frame(height: 28)
                .caseGlass(in: Capsule())
            HStack(spacing: 4) {
                Menu {
                    Button("Open Folder…") { activate(); Task { await browser.chooseFolder() } }
                        .disabled(!browser.canChooseFolder || operations.navigationLocked)
                    Button("Refresh") { activate(); Task { await browser.refresh() } }
                        .disabled(browser.currentURL == nil || browser.isLoading || operations.navigationLocked)
                    if !ancestors.isEmpty {
                        Divider()
                        ForEach(ancestors.reversed(), id: \.self) { value in
                            Button(value.path) { activate(); Task { await browser.navigate(to: value) } }
                                .disabled(operations.navigationLocked)
                        }
                    }
                } label: { Image(systemName: "folder") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Open Folder, Refresh or go to an enclosing folder")
                    .accessibilityLabel("Folder actions").accessibilityIdentifier("folderMenu")
                TextField("Folder path", text: $browser.pathText)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("folderPath")
                    .help("Type a folder path and press Return")
                    .focused($pathFocused)
                    .onChange(of: pathFocused) { _, focused in if focused { activate() } }
                    .onSubmit { activate(); Task { await browser.submitPath() } }
                    .disabled(operations.navigationLocked)
            }
            .padding(.leading, 8).padding(.trailing, 10).frame(height: 28)
            .caseGlass(in: Capsule(), fallbackFill: true)
            trailing
                .frame(width: 28, height: 28)
                .caseGlass(in: Circle())
        }
        .caseGlassContainer(spacing: 6)
        .buttonStyle(.borderless)
        .padding(.horizontal, 8).frame(height: 40)
    }

    private var ancestors: [URL] {
        guard var current = browser.currentURL?.deletingLastPathComponent() else { return [] }
        var result: [URL] = []
        while result.count < 128 {
            result.insert(current, at: 0)
            let parent = current.deletingLastPathComponent()
            if parent == current { break }; current = parent
        }
        return result
    }

    @ViewBuilder private var fileContent: some View {
        switch viewMode {
        case .list:
            FileTableView(browser: browser, operations: operations, activate: activate, focusRequest: focusRequest, isActive: isActive)
        case .icons:
            FileIconView(browser: browser, operations: operations, activate: activate, focusRequest: focusRequest, isActive: isActive)
        case .columns:
            FileColumnsView(browser: browser, operations: operations, activate: activate, focusRequest: focusRequest, isActive: isActive)
        case .gallery:
            FileGalleryView(browser: browser, operations: operations, activate: activate, focusRequest: focusRequest, isActive: isActive)
        }
    }

}
