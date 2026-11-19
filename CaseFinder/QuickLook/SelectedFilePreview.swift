import SwiftUI
import QuickLookUI

/// A selected local item only. Quick Look renders asynchronously using the system
/// provider; no folder-wide thumbnails, playback or download request is started.
struct SelectedFilePreview: View {
    let item: FileItem
    var minimumHeight: CGFloat = 150
    var maximumHeight: CGFloat? = 200
    var body: some View {
        Group {
            if !item.canReadContent {
                Label("Download explicitly before previewing", systemImage: "icloud.and.arrow.down")
                    .foregroundStyle(.secondary)
            } else if !item.canPreviewInline {
                VStack(spacing: 8) {
                    Image(systemName: item.isDirectory ? "folder" : "doc").font(.system(size: 48))
                    if !item.isDirectory { Text("Inline preview requires a regular local file up to 64 MiB.").font(.caption).multilineTextAlignment(.center) }
                }.foregroundStyle(.secondary)
            } else {
                NativeSelectedPreview(url: item.url).id(item)
            }
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: maximumHeight)
        .accessibilityIdentifier("selectedFilePreview")
    }
}

private struct NativeSelectedPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PreviewHost { PreviewHost() }
    func updateNSView(_ host: PreviewHost, context: Context) { host.show(url) }
    static func dismantleNSView(_ host: PreviewHost, coordinator: ()) { host.releasePreview() }

    @MainActor
    final class PreviewHost: NSView {
        private var preview: QLPreviewView?
        private var currentURL: URL?
        func show(_ url: URL) {
            guard currentURL != url else { return }
            if preview == nil {
                let view = QLPreviewView(frame: bounds, style: .compact)
                view?.autostarts = false; view?.shouldCloseWithWindow = false
                if let view {
                    view.autoresizingMask = [.width, .height]; addSubview(view); preview = view
                }
            }
            preview?.previewItem = url as NSURL
            currentURL = url
        }
        func releasePreview() {
            preview?.previewItem = nil; preview?.close(); preview?.removeFromSuperview()
            preview = nil; currentURL = nil
        }
    }
}
