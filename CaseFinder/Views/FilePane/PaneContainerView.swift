import SwiftUI

struct PaneContainerView: View {
    @Bindable var container: PaneContainerViewModel

    var body: some View {
        // Give the native split hierarchy the window's actual available size.
        // Nested hosting views must not feed their fitting sizes back into it.
        GeometryReader { geometry in
            layout.frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    @ViewBuilder private var layout: some View {
        if let zoomed = container.zoomedPaneID, let index = container.panes.firstIndex(where: { $0.id == zoomed }) {
            pane(index)
        } else {
        switch container.layout {
        case .onePane: pane(0)
        case .verticalSplit:
            WorkspaceSplitView(vertical: true, fraction: $container.splitSizes.vertical) { pane(0) } second: { pane(1) }
        case .horizontalSplit:
            WorkspaceSplitView(vertical: false, fraction: $container.splitSizes.horizontal) { pane(0) } second: { pane(1) }
        case .quad:
            WorkspaceSplitView(vertical: false, fraction: $container.splitSizes.quadRows) {
                WorkspaceSplitView(vertical: true, fraction: $container.splitSizes.quadTop) { pane(0) } second: { pane(1) }
            } second: {
                WorkspaceSplitView(vertical: true, fraction: $container.splitSizes.quadBottom) { pane(2) } second: { pane(3) }
            }
        }
        }
    }

    private func pane(_ index: Int) -> some View {
        let pane = container.panes[index]
        let active = container.activePaneID == pane.id
        return GeometryReader { geometry in
            paneContent(pane, active: active)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay {
                    if container.layout != .onePane, active {
                        Rectangle().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("pane-\(pane.number)")
        }
        .frame(minWidth: 280, maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
    }

    private func paneContent(_ pane: FilePaneViewModel, active: Bool) -> some View {
        VStack(spacing: 0) {
            Group {
                HStack(spacing: 8) {
                    Button { container.activate(pane, focus: true) } label: {
                        HStack(spacing: 6) {
                            Text("Pane \(pane.number)").fontWeight(active ? .semibold : .regular)
                            Text(pane.activeTab.title).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                            if active { Text("Active").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("activatePane\(pane.number)")
                    Spacer(minLength: 0)
                    paneControls(pane)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.bar)
                Divider()
            }
            if pane.tabs.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(pane.tabs) { tab in
                            HStack(spacing: 2) {
                                Button {
                                    Task { await container.selectTab(tab.id, in: pane) }
                                } label: {
                                    Label(tab.title, systemImage: "folder").lineLimit(1).frame(minWidth: 60, maxWidth: 150, alignment: .leading)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.borderless).help(tab.browser.savedState.url?.path ?? "New Tab")
                                    .accessibilityIdentifier("paneTab-\(tab.id)")
                                Button { Task { await container.closeTab(tab.id, in: pane) } } label: { Image(systemName: "xmark").font(.caption2) }
                                    .buttonStyle(.borderless).accessibilityLabel("Close " + tab.title)
                            }.padding(.horizontal, 7).padding(.vertical, 5)
                                .background(tab.id == pane.activeTabID ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }.padding(4)
                }.frame(height: 34).scrollIndicators(.hidden).disabled(!container.canChangeLayout || !pane.canChangeTabs)
                Divider()
            }
            FileBrowserView(browser: pane.browser, operations: pane.operations,
                            activate: { container.activate(pane) }, focusRequest: pane.focusRequest, isActive: active, viewMode: pane.activeTab.viewMode)
                .id(pane.activeTabID)
        }
    }

    private func paneControls(_ pane: FilePaneViewModel) -> some View {
        let browser = pane.browser
        let locked = pane.operations.navigationLocked || browser.isChoosingFolder
        return HStack(spacing: 8) {
            Button { container.activate(pane); Task { await browser.goBack() } } label: { Image(systemName: "chevron.left") }
                .help("Back").accessibilityLabel("Back").accessibilityIdentifier("paneBack")
                .disabled(!browser.canGoBack || locked)
            Button { container.activate(pane); Task { await browser.goForward() } } label: { Image(systemName: "chevron.right") }
                .help("Forward").accessibilityLabel("Forward").accessibilityIdentifier("paneForward")
                .disabled(!browser.canGoForward || locked)
            Button { container.activate(pane); Task { await browser.goUp() } } label: { Image(systemName: "arrow.up") }
                .help("Enclosing Folder").accessibilityLabel("Enclosing Folder").accessibilityIdentifier("paneUp")
                .disabled(!browser.canGoUp || locked)
            Button { container.activate(pane); Task { await browser.chooseFolder() } } label: { Image(systemName: "folder") }
                .help("Open Folder").accessibilityLabel("Open Folder").accessibilityIdentifier("paneChooseFolder")
                .disabled(locked || !browser.canChooseFolder)
            Button { container.activate(pane); Task { await browser.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh").accessibilityLabel("Refresh").accessibilityIdentifier("paneRefresh")
                .disabled(browser.currentURL == nil || browser.isLoading || locked)
            Button { container.addTab(in: pane) } label: { Image(systemName: "plus") }
                .help("New Pane Tab").accessibilityLabel("New Pane Tab").accessibilityIdentifier("newPaneTab\(pane.number)")
                .disabled(!container.canChangeLayout || !pane.canChangeTabs || pane.tabs.count >= 16)
        }
        .buttonStyle(.borderless)
    }
}
