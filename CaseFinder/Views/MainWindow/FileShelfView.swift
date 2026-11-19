import SwiftUI

struct FileShelfView: View {
    @Bindable var workspaces: WorkspaceViewModel
    @Bindable var shelf: FileShelfViewModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("File Shelf", systemImage: "tray.full").font(.headline)
                Text("\(shelf.entries.count) reference(s) · this window/session only").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Add Selection") { Task { await workspaces.collectOnShelf() } }
                    .disabled(!workspaces.canCollectOnShelf).accessibilityIdentifier("collectOnShelf")
                Button("Remove References") { shelf.removeSelection() }.disabled(shelf.entries.isEmpty || shelf.isBusy)
                    .help("Remove selected references, or all references when none are selected. Original files are kept.")
                    .accessibilityIdentifier("removeShelfReferences")
                Button("Hide") { workspaces.shelfVisible = false }.accessibilityIdentifier("hideShelf")
            }
            if shelf.entries.isEmpty {
                Text("Collect selected files while browsing, then choose the destination pane. Collection does not copy or move files.")
                    .foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                Table(shelf.entries, selection: $shelf.selection) {
                    TableColumn("Name") { entry in Text(entry.name).help(entry.name) }.width(min: 150, ideal: 230)
                    TableColumn("Original location") { entry in Text(entry.url.path).help(entry.url.path) }.width(min: 250, ideal: 600)
                }.frame(height: 85).accessibilityIdentifier("fileShelfItems")
            }
            HStack {
                Button("Copy to Active Pane…") { workspaces.reviewShelf(move: false) }
                    .disabled(!workspaces.canCopyShelf).accessibilityIdentifier("copyShelfToPane")
                Button("Move to Active Pane…") { workspaces.reviewShelf(move: true) }
                    .disabled(!workspaces.canMoveShelf).accessibilityIdentifier("moveShelfToPane")
                if let destination = workspaces.panes.activePane.browser.currentURL {
                    Text("Destination: " + destination.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(destination.path).accessibilityIdentifier("shelfDestination")
                } else { Text("Open a destination folder in a pane.").font(.caption).foregroundStyle(.secondary) }
                if shelf.isBusy { ProgressView().controlSize(.small) }
            }
            if let error = shelf.failure { Text(error).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).accessibilityIdentifier("shelfError") }
        }.padding(12).accessibilityElement(children: .contain).accessibilityIdentifier("fileShelf")
    }
}

struct FileShelfReviewView: View {
    let review: FileShelfReview
    let cancel: () -> Void
    let confirm: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(review.move ? "Review Shelf Move" : "Review Shelf Copy").font(.title2)
            Text("\(review.entries.count) item(s) to \(review.destination.path)").textSelection(.enabled)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(review.entries) { entry in Text(entry.url.path).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 140)
            Text("Each source is checked again before its transfer and every retry. Existing name conflicts require a decision; Keep Both remains the default. Removing a reference never deletes its source.")
                .font(.callout).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(review.move ? "Move Reviewed Items" : "Copy Reviewed Items", action: confirm)
                    .accessibilityIdentifier("confirmShelfTransfer")
            }
        }.padding(20).frame(width: 580).accessibilityElement(children: .contain).accessibilityIdentifier("shelfReview")
    }
}
