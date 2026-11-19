import SwiftUI

struct FileBrowserView: View {
    @Bindable var browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    var activate: () -> Void = {}
    var focusRequest = 0
    var isActive = true
    var viewMode: BrowserViewMode = .list
    @FocusState private var pathFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let url = browser.currentURL {
                    FolderBreadcrumbView(url: url) { target in activate(); Task { await browser.navigate(to: target) } }
                        .disabled(operations.navigationLocked)
                } else {
                    HStack { Label("No folder open", systemImage: "folder"); Spacer() }
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 9).padding(.top, 5)
                }
            }.frame(height: 24)
            HStack {
                TextField("Folder path", text: $browser.pathText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("folderPath")
                    .focused($pathFocused)
                    .onChange(of: pathFocused) { _, focused in if focused { activate() } }
                    .onSubmit { activate(); Task { await browser.submitPath() } }
                Button("Go") { activate(); Task { await browser.submitPath() } }
                    .disabled(browser.pathText.isEmpty)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .disabled(operations.navigationLocked)
            Divider()

            if let current = browser.currentURL, operations.evidence.source(containing: current) != nil {
                Label("EVIDENCE — READ ONLY", systemImage: "lock.fill")
                    .font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(10)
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
            HStack {
                Text(browser.currentURL == nil ? "No folder open" : "\(browser.items.count) items")
                Spacer()
                if operations.isBusy { ProgressView().controlSize(.small) }
                Text(operations.dropPreview.isEmpty ? operations.status : operations.dropPreview)
                    .lineLimit(2).accessibilityIdentifier("operationStatus")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(8)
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
