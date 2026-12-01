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
    @FocusState private var pathFocused: Bool
    @FocusState private var filterFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            navigationRow
            if browser.isFilterVisible { filterBar }
            Divider()

            if let current = browser.currentURL, operations.evidence.source(containing: current) != nil {
                Label("EVIDENCE — READ ONLY", systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.yellow.opacity(0.18), in: Capsule())
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .help("VieFinder blocks changes to this source. App-level protection is not a hardware write blocker.")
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
                    } else if browser.isFiltering && browser.visibleItems.isEmpty && !browser.isLoading {
                        ContentUnavailableView("No Matches", systemImage: "line.3.horizontal.decrease",
                                               description: Text("No item in this folder matches “\(browser.filterText)”. Subfolders are not searched."))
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
                    if browser.currentURL != nil {
                        Text(browser.isFiltering ? String(localized: "\(browser.visibleItems.count) of \(browser.items.count) items") : String(localized: "\(browser.items.count) items"))
                    }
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
        .onChange(of: browser.isFilterVisible) { _, visible in if visible { activate(); filterFocused = true } }
        .modifier(FileOperationDialogs(operations: operations))
        .task {
            while !Task.isCancelled {
                await browser.refreshCloudStates()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
        .task(id: browser.currentURL) {
            // Refresh when items in this folder change on disk or in iCloud, keeping the
            // selection, path draft and history. Bursts are coalesced.
            guard let url = browser.currentURL else { return }
            let (events, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let watcher = FolderWatcher(url) { continuation.yield() }
            defer { watcher?.stop(); continuation.finish() }
            for await _ in events {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                await browser.refreshFromOtherPane()
            }
        }
    }

    private var navigationRow: some View {
        HStack(spacing: 8) {
            leading
                .padding(.horizontal, CaseGlass.isAvailable ? 5 : 0).frame(height: 30)
                .caseGlass(in: Capsule())
            HStack(spacing: 6) {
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
                } label: { Image(systemName: "folder").frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Open Folder, Refresh or go to an enclosing folder")
                    .accessibilityLabel("Folder actions").accessibilityIdentifier("folderMenu")
                // The real path field stays in place; while it is not being edited a
                // breadcrumb covers its leading part. Clicking the free space (or the
                // current folder's name) edits the path.
                TextField("Folder path", text: $browser.pathText)
                    .textFieldStyle(.plain)
                    .foregroundStyle(showsBreadcrumb ? Color.clear : Color.primary)
                    .accessibilityIdentifier("folderPath")
                    .help("Click to type a folder path, then press Return. Escape cancels.")
                    .focused($pathFocused)
                    .onChange(of: pathFocused) { _, focused in if focused { activate() } }
                    .onSubmit {
                        activate()
                        Task {
                            await browser.submitPath()
                            if browser.failure == nil { pathFocused = false }
                        }
                    }
                    .onExitCommand { browser.pathText = browser.currentURL?.path ?? ""; pathFocused = false }
                    .disabled(operations.navigationLocked)
                    .overlay(alignment: .leading) { if showsBreadcrumb { breadcrumb } }
                Button { browser.isFilterVisible.toggle(); if !browser.isFilterVisible { browser.filterText = "" } } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(browser.isFilterVisible ? Color.accentColor : Color.secondary)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .help("Filter this folder (⌥⌘F)")
                .accessibilityLabel("Filter This Folder").accessibilityIdentifier("toggleFolderFilter")
                .disabled(browser.currentURL == nil)
            }
            .padding(.leading, 8).padding(.trailing, 6).frame(height: 30)
            .caseGlass(in: Capsule(), fallbackFill: true)
        }
        .caseGlassContainer(spacing: 8)
        .buttonStyle(.borderless)
        .padding(.horizontal, 10).frame(height: 46)
    }

    private var showsBreadcrumb: Bool { browser.currentURL != nil && !pathFocused }

    /// Up to the last three folders of the current path. When they do not fit, leading
    /// folders are dropped (they stay in the folder menu) instead of cutting names.
    private var breadcrumb: some View {
        let full = ancestors + [browser.currentURL].compactMap { $0 }
        return GeometryReader { geometry in
            ViewThatFits(in: .horizontal) {
                crumbs(Array(full.suffix(3)), truncating: false)
                crumbs(Array(full.suffix(2)), truncating: false)
                crumbs(Array(full.suffix(1)), truncating: true)
            }
            // Keep the middle and trailing space free so a click there edits the path.
            .frame(maxWidth: geometry.size.width * 0.48, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("folderBreadcrumbs")
    }

    private func crumbs(_ chain: [URL], truncating: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(chain.enumerated()), id: \.element) { index, url in
                if index > 0 {
                    Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary).allowsHitTesting(false)
                }
                if url == browser.currentURL {
                    Text(displayName(url)).fontWeight(.semibold).lineLimit(1).truncationMode(.tail)
                        .fixedSize(horizontal: !truncating, vertical: false)
                        .help(url.path).allowsHitTesting(false)
                } else {
                    Button(displayName(url)) { activate(); Task { await browser.navigate(to: url) } }
                        .buttonStyle(.plain).foregroundStyle(.secondary).lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .help(url.path).disabled(operations.navigationLocked)
                }
            }
        }
    }

    private func displayName(_ url: URL) -> String { url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
            TextField("Filter this folder", text: $browser.filterText)
                .textFieldStyle(.plain)
                .focused($filterFocused)
                .accessibilityIdentifier("folderFilter")
                .onExitCommand { browser.filterText = ""; browser.isFilterVisible = false }
            if browser.isFiltering {
                Text("\(browser.visibleItems.count) of \(browser.items.count)").font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("folderFilterCount")
            }
            Button { browser.filterText = ""; browser.isFilterVisible = false } label: {
                Image(systemName: "xmark.circle.fill").frame(width: 24, height: 24).contentShape(Rectangle())
            }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .accessibilityLabel("Close Filter").accessibilityIdentifier("closeFolderFilter")
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 30)
        .caseGlass(in: Capsule(), fallbackFill: true)
        .padding(.horizontal, 10).padding(.bottom, 8)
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
        }
    }

}
