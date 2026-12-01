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
            FileBrowserView(browser: pane.browser, operations: pane.operations,
                            activate: { container.activate(pane) }, focusRequest: pane.focusRequest, isActive: active, viewMode: pane.activeTab.viewMode,
                            leading: AnyView(leadingControls(pane, active: active, multiPane: multiPane)))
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

}
