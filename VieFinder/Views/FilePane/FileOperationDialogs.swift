import SwiftUI

struct FileOperationDialogs: ViewModifier {
    @Bindable var operations: FileOperationsViewModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $operations.namePrompt) { prompt in
                FileNameSheet(prompt: prompt) { value in Task { await operations.submitName(value) } }
            }
            .sheet(item: Binding(get: { operations.conflict }, set: { _ in })) { conflict in
                FileConflictSheet(conflict: conflict, decide: operations.decideConflict)
                    .interactiveDismissDisabled()
                    .onDisappear { operations.cancelConflictIfPending(conflict.id) }
            }
            .alert("Move \(operations.trashSelection.count) items to Trash?", isPresented: $operations.showTrashConfirmation) {
                Button("Cancel", role: .cancel) { operations.trashSelection = [] }
                Button("Move to Trash", role: .destructive) { Task { await operations.moveConfirmedItemsToTrash() } }
            } message: { Text("You can recover these items from Trash in Finder.") }
    }
}

private struct FileNameSheet: View {
    @State var prompt: FileNamePrompt
    let submit: (FileNamePrompt) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(prompt.title).font(.headline)
            TextField("Name", text: $prompt.name).focused($focused)
                .accessibilityIdentifier("operationName")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(prompt.title) { submit(prompt) }
                    .keyboardShortcut(.defaultAction).disabled(prompt.name.isEmpty)
            }
        }
        .padding(24).frame(width: 380)
        .onAppear { focused = true }
    }
}

private struct FileConflictSheet: View {
    let conflict: FileConflict
    let decide: (ConflictDecision) -> Void
    @State private var applyToAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("\(conflict.destination.lastPathComponent) already exists.", systemImage: "doc.on.doc")
                .font(.headline)
            Text(conflict.destination.deletingLastPathComponent().path).textSelection(.enabled)
            Text(conflict.canReplace
                 ? String(localized: "Replace puts the previous item in Trash. Restore it by dragging it out in Finder. A replaced folder is replaced in full; its contents are not merged.")
                 : String(localized: "Source and destination refer to the same item. Choose Keep Both to create a separate copy."))
            Toggle("Apply to all conflicts in this operation", isOn: $applyToAll)
            HStack {
                Button("Cancel", role: .cancel) { choose(.cancel) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Skip") { choose(.skip) }
                Button("Keep Both") { choose(.keepBoth) }.keyboardShortcut(.defaultAction)
                Button("Replace", role: .destructive) { choose(.replace) }.disabled(!conflict.canReplace)
            }
        }
        .padding(24).frame(width: 560)
        .accessibilityIdentifier("fileConflict")
    }

    private func choose(_ choice: ConflictChoice) { decide(ConflictDecision(choice: choice, applyToAll: applyToAll)) }
}
