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
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("pane-\(pane.number)")
        }
        .frame(minWidth: 280, maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
    }

    private func paneContent(_ pane: FilePaneViewModel, active: Bool) -> some View {
        let multiPane = container.layout != .onePane
        return VStack(spacing: 0) {
            // Only the pane that receives commands carries the accent line.
            Rectangle().fill(multiPane && active ? Color.accentColor : Color.clear).frame(height: 2)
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
                                }.buttonStyle(.borderless).help(tab.browser.savedState.url?.path ?? String(localized: "New Tab"))
                                    .accessibilityIdentifier("paneTab-\(tab.id)")
                                Button { Task { await container.closeTab(tab.id, in: pane) } } label: { Image(systemName: "xmark").font(.caption2) }
                                    .buttonStyle(.borderless).accessibilityLabel(String(localized: "Close \(tab.title)"))
                            }.padding(.horizontal, 7).padding(.vertical, 5)
                                .background(tab.id == pane.activeTabID ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }.padding(4)
                }.frame(height: 34).scrollIndicators(.hidden).disabled(!container.canChangeLayout || !pane.canChangeTabs)
                Divider()
            }
            FileBrowserView(browser: pane.browser, operations: pane.operations,
                            activate: { container.activate(pane) }, focusRequest: pane.focusRequest, isActive: active, viewMode: pane.activeTab.viewMode,
                            leading: AnyView(leadingControls(pane, active: active, multiPane: multiPane)),
                            trailing: AnyView(trailingControls(pane)))
                .id(pane.activeTabID)
        }
    }

    private func leadingControls(_ pane: FilePaneViewModel, active: Bool, multiPane: Bool) -> some View {
        let browser = pane.browser
        let locked = pane.operations.navigationLocked || browser.isChoosingFolder
        return HStack(spacing: 4) {
            if multiPane {
                Button { container.activate(pane, focus: true) } label: {
                    Text("\(pane.number)")
                        .font(.caption2.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(active ? Color.white : Color.secondary)
                        .frame(width: 20, height: 20)
                        .background(active ? Color.accentColor : Color.secondary.opacity(0.15), in: Circle())
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(active ? String(localized: "Pane \(pane.number) receives commands") : String(localized: "Make Pane \(pane.number) active"))
                .accessibilityLabel(active ? String(localized: "Pane \(pane.number), Active") : String(localized: "Pane \(pane.number)"))
                .accessibilityIdentifier("activatePane\(pane.number)")
            }
            Button { container.activate(pane); Task { await browser.goBack() } } label: { Image(systemName: "chevron.left").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .help("Back").accessibilityLabel("Back").accessibilityIdentifier("paneBack")
                .disabled(!browser.canGoBack || locked)
            Button { container.activate(pane); Task { await browser.goForward() } } label: { Image(systemName: "chevron.right").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .help("Forward").accessibilityLabel("Forward").accessibilityIdentifier("paneForward")
                .disabled(!browser.canGoForward || locked)
        }
    }

    private func trailingControls(_ pane: FilePaneViewModel) -> some View {
        Button { container.addTab(in: pane) } label: { Image(systemName: "plus").frame(width: 30, height: 30).contentShape(Circle()) }
            .help("New Pane Tab").accessibilityLabel("New Pane Tab").accessibilityIdentifier("newPaneTab\(pane.number)")
            .disabled(!container.canChangeLayout || !pane.canChangeTabs || pane.tabs.count >= 16)
    }
}
