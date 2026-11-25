import SwiftUI

extension ActivityEntry.Outcome {
    var color: Color {
        switch self {
        case .completed: .green
        case .warning: .orange
        case .failed: .red
        case .undone: .secondary
        }
    }
}

extension ActivityEntry {
    var displaySymbol: String { role == .original ? kind.symbol : "arrow.uturn.backward" }
    var tint: Color { kind == .evidenceCopy ? .orange : .accentColor }
}

/// Icon, time, title, route and result of one entry.
struct ActivityRow: View {
    let entry: ActivityEntry
    var showsDate = false

    var body: some View {
        HStack(spacing: 10) {
            Text(showsDate ? entry.date.formatted(date: .abbreviated, time: .shortened) : entry.date.formatted(date: .omitted, time: .shortened))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(minWidth: showsDate ? 110 : 44, alignment: .leading)
            Image(systemName: entry.displaySymbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(entry.tint)
                .frame(width: 24, height: 24)
                .background(entry.tint.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(entry.outcome == .undone ? .secondary : .primary)
                if !entry.route.isEmpty {
                    Text(entry.route).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label {
                Text(entry.resultText).lineLimit(1)
            } icon: {
                Circle().fill(entry.outcome.color).frame(width: 7, height: 7)
            }
            .font(.caption).foregroundStyle(entry.outcome == .undone ? .secondary : entry.outcome.color)
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The Activity tab of the lower drawer: recent operations of the active Workspace.
struct ActivityDrawerView: View {
    @Bindable var workspaces: WorkspaceViewModel

    private var entries: [ActivityEntry] { Array(workspaces.library.activity.entries(for: workspaces.activeWorkspaceID).prefix(20)) }

    var body: some View {
        if entries.isEmpty {
            ContentUnavailableView {
                Label("No activity yet", systemImage: "list.bullet.rectangle")
            } description: {
                Text("Renames, moves, copies and Trash operations in this Workspace appear here.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let undo = workspaces.undoTarget?.id, redo = workspaces.redoTarget?.id
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(entries) { entry in
                        HStack(spacing: 10) {
                            ActivityRow(entry: entry)
                            if entry.id == undo || entry.id == redo {
                                Button {
                                    Task { await workspaces.reviewUndo(entry) }
                                } label: {
                                    Label(entry.id == redo ? String(localized: "Redo") : String(localized: "Undo"),
                                          systemImage: entry.id == redo ? "arrow.uturn.forward" : "arrow.uturn.backward")
                                }
                                .controlSize(.small).buttonStyle(.borderedProminent)
                                .disabled(!workspaces.canReviewUndo)
                                .accessibilityIdentifier(entry.id == redo ? "activityRedo" : "activityUndo")
                            } else {
                                Color.clear.frame(width: 76, height: 1)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(entry.id == entries.first?.id ? Color.accentColor.opacity(0.06) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
            }
            .accessibilityIdentifier("activityDrawerList")
        }
    }
}

/// Review sheet shown before Undo or Redo changes anything.
struct ActivityUndoSheetView: View {
    @Bindable var workspaces: WorkspaceViewModel
    let sheet: ActivityUndoSheet

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let plan = sheet.plan {
                checks(plan)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Each item is checked first: same file identity, same size and modification date, and its original name still free.")
                    Text("VieFinder never writes into an Evidence Source. Every Undo is recorded in the Activity Log.")
                }
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking items…") }
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
            buttons
        }
        .padding(22)
        .frame(width: 560)
        .accessibilityIdentifier("activityUndoSheet")
    }

    private var actionTitle: String { sheet.entry.role == .original ? sheet.entry.actionTitle : sheet.entry.title }

    @ViewBuilder private var header: some View {
        let plan = sheet.plan
        let blocked = plan?.blockedSteps.count ?? 0, total = plan?.steps.count ?? 0
        let warning = sheet.result == nil && blocked > 0
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: sheet.result != nil ? "checkmark" : warning ? "exclamationmark.triangle" : (sheet.isRedo ? "arrow.uturn.forward" : "arrow.uturn.backward"))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(sheet.result != nil ? Color.green : warning ? Color.orange : Color.accentColor)
                .frame(width: 40, height: 40)
                .background((sheet.result != nil ? Color.green : warning ? Color.orange : Color.accentColor).opacity(0.13), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let result = sheet.result {
                        Text(sheet.isRedo ? String(localized: "Redid \(result.completed) of \(total) items")
                                          : String(localized: "Restored \(result.completed) of \(total) items"))
                    } else if warning && blocked == total {
                        Text("Nothing can be undone safely")
                    } else if warning {
                        Text(sheet.isRedo ? String(localized: "Only \(total - blocked) of \(total) items can be redone")
                                          : String(localized: "Only \(total - blocked) of \(total) items can be undone"))
                    } else {
                        Text(sheet.isRedo ? String(localized: "Redo “\(sheet.entry.actionTitle)”?") : String(localized: "Undo “\(actionTitle)”?"))
                    }
                }
                .font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(detail(blocked: blocked, total: total))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func detail(blocked: Int, total: Int) -> String {
        if let result = sheet.result {
            return result.blocked == 0 ? String(localized: "Done. You can review it in the Activity Log.")
                                       : String(localized: "\(result.blocked) items were left as they are. Details are in the Activity Log.")
        }
        let when = sheet.entry.date.formatted(date: .abbreviated, time: .shortened)
        if sheet.plan == nil { return String(localized: "Performed \(when).") }
        if blocked == 0 { return String(localized: "Performed \(when). Every item is still as VieFinder left it.") }
        if blocked == total { return String(localized: "Every item changed or its original place is taken. Nothing will be changed.") }
        return String(localized: "Items that changed after the operation are left alone. The others are reversed.")
    }

    private func checks(_ plan: ActivityUndoPlan) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Item now → after Undo").frame(maxWidth: .infinity, alignment: .leading)
                Text("Check")
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 6)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(plan.steps) { step in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: step.blocked == nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(step.blocked == nil ? Color.green : Color.red)
                                .accessibilityLabel(step.blocked == nil ? String(localized: "Passed") : String(localized: "Blocked"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: "\(step.current.lastPathComponent)  →  \(target(step))")
                                    .lineLimit(1).truncationMode(.middle)
                                Text(step.blocked ?? String(localized: "Identity, size and date match · original place is free"))
                                    .font(.caption).foregroundStyle(step.blocked == nil ? Color.secondary : Color.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator))
    }

    private func target(_ step: ActivityUndoStep) -> String {
        switch step.action {
        case .moveToTrash: String(localized: "Trash")
        case .restoreName: step.target?.lastPathComponent ?? ""
        case .moveBack, .putBack:
            step.target.map { "\($0.deletingLastPathComponent().lastPathComponent)/\($0.lastPathComponent)" } ?? ""
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            Button("Open Activity Log…") { workspaces.showActivityLog?() }
                .buttonStyle(.link)
            Spacer()
            if sheet.result != nil {
                Button("Done") { workspaces.closeUndoSheet() }
                    .keyboardShortcut(.defaultAction).accessibilityIdentifier("activityUndoDone")
            } else {
                Button("Cancel") { workspaces.closeUndoSheet() }
                    .keyboardShortcut(.cancelAction).disabled(sheet.isRunning)
                let runnable = sheet.plan?.runnable.count ?? 0, total = sheet.plan?.steps.count ?? 0
                Button {
                    Task { await workspaces.confirmUndo() }
                } label: {
                    if sheet.isRunning { ProgressView().controlSize(.small) }
                    else if runnable < total && runnable > 0 {
                        Text(sheet.isRedo ? String(localized: "Redo \(runnable) Items") : String(localized: "Undo \(runnable) Items"))
                    } else { Text(sheet.isRedo ? String(localized: "Redo") : String(localized: "Undo")) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(sheet.plan == nil || runnable == 0 || sheet.isRunning)
                .accessibilityIdentifier("activityUndoConfirm")
            }
        }
    }
}

/// Presents the Undo/Redo review sheet for a Workspace window.
struct ActivityUndoSheetHost: ViewModifier {
    @Bindable var workspaces: WorkspaceViewModel

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { workspaces.undoSheet != nil }, set: { if !$0 { workspaces.closeUndoSheet() } })) {
            if let sheet = workspaces.undoSheet {
                ActivityUndoSheetView(workspaces: workspaces, sheet: sheet).interactiveDismissDisabled(sheet.isRunning)
            }
        }
    }
}
