import SwiftUI

struct FileGalleryView: View {
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    let activate: () -> Void
    let focusRequest: Int
    let isActive: Bool
    private var selected: FileItem? { browser.items.first { browser.selection.contains($0.id) } }
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if let selected {
                    SelectedFilePreview(item: selected, minimumHeight: 60, maximumHeight: nil)
                        .id(selected).frame(height: max(60, min(280, geometry.size.height * 0.58)))
                } else {
                    Label("Select a local file to preview", systemImage: "photo.on.rectangle")
                        .foregroundStyle(.secondary).frame(height: max(50, geometry.size.height * 0.35))
                }
                Divider()
                FileIconView(browser: browser, operations: operations, activate: activate, focusRequest: focusRequest, isActive: isActive)
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("fileGallery")
    }
}

/// A shallow parent/current hierarchy. Parent access is never requested or
/// expanded recursively; inaccessible parents leave the current browser usable.
struct FileColumnsView: View {
    let browser: FileBrowserViewModel
    let operations: FileOperationsViewModel
    let activate: () -> Void
    let focusRequest: Int
    let isActive: Bool
    @State private var siblings: [FileItem] = []
    @State private var notice: String?
    @State private var loading = false
    private var parent: URL? {
        browser.currentURL.flatMap { $0.deletingLastPathComponent() == $0 ? nil : $0.deletingLastPathComponent() }
    }
    var body: some View {
        HStack(spacing: 0) {
            if let parent {
                VStack(alignment: .leading, spacing: 6) {
                    Text(parent.lastPathComponent.isEmpty ? parent.path : parent.lastPathComponent)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).help(parent.path).padding(.horizontal, 8)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(siblings) { item in
                                Button { activate(); Task { await browser.navigate(to: item.url) } } label: {
                                    Label(item.name, systemImage: "folder").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(5)
                                }.buttonStyle(.plain).help(item.url.path)
                                    .background(item.url == browser.currentURL ? Color.accentColor.opacity(0.15) : Color.clear)
                            }
                            if let notice { Text(notice).font(.caption).foregroundStyle(.secondary).padding(8) }
                            if loading { ProgressView().controlSize(.small).padding(8) }
                        }
                    }
                }.frame(width: 155).padding(.top, 6).background(.bar)
                    .disabled(operations.navigationLocked || browser.isLoading)
                Divider()
            }
            FileTableView(browser: browser, operations: operations, activate: activate, focusRequest: focusRequest, isActive: isActive)
        }
        .task(id: parent) {
            siblings = []; notice = nil
            guard let parent else { return }
            loading = true; defer { loading = false }
            do {
                let values = try await FileSystemService().contents(of: parent)
                try Task.checkCancellation(); siblings = values.filter(\.isBrowsableDirectory)
            } catch is CancellationError { }
            catch { notice = "Parent unavailable. Use the current folder or explicitly choose another location." }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("fileColumns")
    }
}

struct FolderBreadcrumbView: View {
    let url: URL
    let navigate: (URL) -> Void
    private var ancestors: [URL] {
        var result: [URL] = [], current = url
        while result.count < 128 {
            result.insert(current, at: 0)
            let parent = current.deletingLastPathComponent()
            if parent == current { break }; current = parent
        }
        return result
    }
    var body: some View {
        HStack(spacing: 5) {
            Menu {
                ForEach(ancestors, id: \.self) { value in Button(value.path) { navigate(value) } }
            } label: { Image(systemName: "folder") }.menuStyle(.borderlessButton).fixedSize()
                .help("Enclosing folders").accessibilityLabel("Enclosing folders")
            ForEach(Array(ancestors.suffix(3)), id: \.self) { value in
                Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary)
                Button(value.lastPathComponent.isEmpty ? value.path : value.lastPathComponent) { navigate(value) }
                    .buttonStyle(.plain).lineLimit(1).truncationMode(.middle).help(value.path)
            }
            Spacer(minLength: 0)
        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 9).padding(.top, 5)
            .accessibilityElement(children: .contain).accessibilityIdentifier("folderBreadcrumbs")
    }
}
