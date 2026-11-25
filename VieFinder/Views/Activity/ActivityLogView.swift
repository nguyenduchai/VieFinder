import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ActivityRange: String, CaseIterable, Identifiable {
    case today, week, month, all
    var id: Self { self }
    var title: String {
        switch self {
        case .today: String(localized: "Today")
        case .week: String(localized: "7 Days")
        case .month: String(localized: "30 Days")
        case .all: String(localized: "All")
        }
    }
    func includes(_ date: Date, now: Date = Date()) -> Bool {
        switch self {
        case .today: Calendar.current.isDate(date, inSameDayAs: now)
        case .week: date >= now.addingTimeInterval(-7 * 86_400)
        case .month: date >= now.addingTimeInterval(-30 * 86_400)
        case .all: true
        }
    }
}

/// The Activity Log window: every recorded operation, filters, details and CSV export.
struct ActivityLogView: View {
    let library: WorkspaceLibrary
    let undo: @MainActor (ActivityEntry) -> Void
    let canUndo: @MainActor (ActivityEntry) -> Bool
    let window: @MainActor () -> NSWindow?
    let openSettings: @MainActor () -> Void
    @State private var range: ActivityRange = .week
    @State private var kind: ActivityKind?
    @State private var outcome: ActivityEntry.Outcome?
    @State private var workspaceID: UUID?
    @State private var search = ""
    @State private var selection: ActivityEntry.ID?
    @State private var exportFailure: String?

    private var journal: ActivityJournal { library.activity }

    private var filtered: [ActivityEntry] {
        journal.entries.filter { entry in
            range.includes(entry.date)
                && (kind == nil || entry.kind == kind)
                && (outcome == nil || entry.outcome == outcome)
                && (workspaceID == nil || entry.workspaceID == workspaceID)
                && (search.isEmpty || matches(entry, search))
        }
    }

    private func matches(_ entry: ActivityEntry, _ text: String) -> Bool {
        let haystack = [entry.title, entry.route] + entry.items.flatMap { [$0.original?.lastPathComponent, $0.result.lastPathComponent].compactMap { $0 } } + entry.notes
        return haystack.contains { $0.vieFinderMatches(text) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                filters.frame(minWidth: 190, idealWidth: 210, maxWidth: 260)
                list.frame(minWidth: 380)
                detail.frame(minWidth: 320, idealWidth: 380, maxWidth: 520)
            }
            Divider()
            footer
        }
        .frame(minWidth: 960, minHeight: 520)
        .searchable(text: $search, placement: .toolbar, prompt: Text("Search files and folders"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { export() } label: { Label("Export CSV…", systemImage: "square.and.arrow.down") }
                    .labelStyle(.titleAndIcon)
                    .disabled(filtered.isEmpty)
                    .help("Export the entries shown to a CSV file")
                    .accessibilityIdentifier("activityExport")
            }
        }
        .navigationSubtitle(String(localized: "\(filtered.count) entries"))
        .alert("Unable to export the Activity Log", isPresented: Binding(get: { exportFailure != nil }, set: { if !$0 { exportFailure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(exportFailure ?? "") }
    }

    // MARK: Filters

    private var filters: some View {
        List {
            Section("Time") {
                ForEach(ActivityRange.allCases) { value in
                    filterRow(value.title, selected: range == value) { range = value }
                }
            }
            Section("Workspace") {
                filterRow(String(localized: "All Workspaces"), selected: workspaceID == nil) { workspaceID = nil }
                ForEach(library.workspaces) { workspace in
                    filterRow(workspace.displayName, selected: workspaceID == workspace.id) { workspaceID = workspace.id }
                }
            }
            Section("Operation") {
                filterRow(String(localized: "All"), selected: kind == nil) { kind = nil }
                ForEach(ActivityKind.allCases) { value in
                    filterRow(value.filterTitle, symbol: value.symbol, selected: kind == value) { kind = value }
                }
            }
            Section("Result") {
                filterRow(String(localized: "All"), selected: outcome == nil) { outcome = nil }
                ForEach(ActivityEntry.Outcome.allCases) { value in
                    filterRow(value.title, dot: value.color, selected: outcome == value) { outcome = value }
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("activityFilters")
    }

    private func filterRow(_ title: String, symbol: String? = nil, dot: Color? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).frame(width: 16).foregroundStyle(.secondary) }
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fontWeight(selected ? .semibold : .regular)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: List

    private var list: some View {
        Group {
            if filtered.isEmpty {
                ContentUnavailableView {
                    Label(journal.entries.isEmpty ? String(localized: "No activity yet") : String(localized: "No matching activity"),
                          systemImage: "list.bullet.rectangle")
                } description: {
                    Text(journal.entries.isEmpty ? String(localized: "File operations you perform in VieFinder appear here.")
                                                 : String(localized: "Change the filters or search text."))
                }
            } else {
                List(selection: $selection) {
                    ForEach(groupedDays, id: \.0) { day, entries in
                        Section(day) {
                            ForEach(entries) { entry in
                                ActivityRow(entry: entry).tag(entry.id).padding(.vertical, 2).listRowSeparator(.hidden)
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .accessibilityIdentifier("activityList")
            }
        }
    }

    private var groupedDays: [(String, [ActivityEntry])] {
        var result: [(String, [ActivityEntry])] = []
        for entry in filtered {
            let day = Calendar.current.isDateInToday(entry.date) ? String(localized: "Today")
                : Calendar.current.isDateInYesterday(entry.date) ? String(localized: "Yesterday")
                : entry.date.formatted(date: .complete, time: .omitted)
            if result.last?.0 == day { result[result.count - 1].1.append(entry) } else { result.append((day, [entry])) }
        }
        return result
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if let entry = selection.flatMap(journal.entry) ?? filtered.first {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: entry.displaySymbol)
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(entry.tint)
                            .frame(width: 34, height: 34).background(entry.tint.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title).font(.headline).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            Text(subtitle(entry)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Label { Text(outcomeText(entry)).fontWeight(.semibold) } icon: { Circle().fill(entry.outcome.color).frame(width: 8, height: 8) }
                        .font(.callout)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(entry.outcome.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 5) {
                        ForEach(facts(entry), id: \.0) { key, value in
                            GridRow {
                                Text(key).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.callout)
                    if !entry.items.isEmpty { itemList(entry) }
                    if !entry.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Not changed").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(Array(entry.notes.prefix(50).enumerated()), id: \.offset) { _, note in
                                Text(note).font(.caption).textSelection(.enabled)
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        if canUndo(entry) {
                            Button(entry.role == .undo ? String(localized: "Redo This Operation…") : String(localized: "Undo This Operation…")) { undo(entry) }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("activityLogUndo")
                        }
                        Button("Copy Details") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(ActivityCSV.text(entry, workspace: workspaceName(entry.workspaceID)), forType: .string)
                        }
                    }
                    if let block = journal.undoBlock(entry), block != .alreadyUndone {
                        Text(block.reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(18)
            }
        } else {
            ContentUnavailableView("Select an entry", systemImage: "sidebar.right")
        }
    }

    private func workspaceName(_ id: UUID) -> String {
        library.workspaces.first { $0.id == id }?.displayName ?? String(localized: "Deleted Workspace")
    }

    private func subtitle(_ entry: ActivityEntry) -> String {
        "\(entry.date.formatted(date: .abbreviated, time: .standard)) · \(workspaceName(entry.workspaceID))"
    }

    private func outcomeText(_ entry: ActivityEntry) -> String {
        switch entry.outcome {
        case .completed: entry.kind == .evidenceCopy ? String(localized: "Completed · every hash matches") : String(localized: "Completed")
        case .warning: String(localized: "Completed with warnings · \(entry.resultText)")
        case .failed: String(localized: "Failed")
        case .undone: entry.undoneAt.map { String(localized: "Undone \($0.formatted(date: .abbreviated, time: .shortened))") } ?? String(localized: "Undone")
        }
    }

    private func facts(_ entry: ActivityEntry) -> [(String, String)] {
        var rows: [(String, String)] = []
        if let source = entry.sourceFolder { rows.append((String(localized: "From"), source.path)) }
        if let destination = entry.destinationFolder, destination != entry.sourceFolder { rows.append((String(localized: "To"), destination.path)) }
        rows.append((String(localized: "Items"), String(localized: "\(entry.completed) of \(entry.requested) changed")))
        if entry.skipped > 0 { rows.append((String(localized: "Skipped"), "\(entry.skipped)")) }
        if entry.blocked > 0 { rows.append((String(localized: "Left as is"), "\(entry.blocked)")) }
        if let verified = entry.verified { rows.append((String(localized: "Verified"), "\(verified) / \(entry.requested) · \(entry.algorithm ?? "")")) }
        if let failure = entry.failure { rows.append((String(localized: "Error"), failure)) }
        if entry.truncated { rows.append((String(localized: "Note"), String(localized: "Too many items to list."))) }
        return rows
    }

    private func itemList(_ entry: ActivityEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "\(entry.items.count) items")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entry.items.prefix(100).enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.original?.lastPathComponent ?? item.result.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text(itemDetail(item)).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                }
                if entry.items.count > 100 {
                    Text(String(localized: "\(entry.items.count - 100) more in the CSV export")).font(.caption).foregroundStyle(.secondary).padding(8)
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator))
            .textSelection(.enabled)
        }
    }

    private func itemDetail(_ item: ActivityItem) -> String {
        switch item.change {
        case .relocated:
            item.original?.deletingLastPathComponent() == item.result.deletingLastPathComponent()
                ? "→ \(item.result.lastPathComponent)" : "→ \(item.result.path)"
        case .trashed: String(localized: "→ Trash")
        case .created: item.result.path
        }
    }

    // MARK: Footer and export

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle").accessibilityHidden(true)
            Text("An operational log for review and troubleshooting — not a legal audit trail. Verification reports are still exported separately.")
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Text(String(localized: "On this Mac only · kept \(journal.retentionDays) days"))
                .fixedSize()
            Button("Settings…") { openSettings() }.buttonStyle(.link)
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .accessibilityIdentifier("activityDisclaimer")
    }

    private func export() {
        let entries = filtered
        let names = Dictionary(uniqueKeysWithValues: library.workspaces.map { ($0.id, $0.displayName) })
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "VieFinder Activity \(Date().formatted(.iso8601.year().month().day())).csv"
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let text = ActivityCSV.csv(entries, workspaceName: { names[$0] ?? "" })
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try Data(text.utf8).write(to: url, options: .atomic) }
            catch { exportFailure = error.localizedDescription }
        }
        if let window = window() { panel.beginSheetModal(for: window, completionHandler: finish) }
        else { finish(panel.runModal()) }
    }
}

/// CSV columns stay English and stable so exported files can be compared and parsed.
enum ActivityCSV {
    static func csv(_ entries: [ActivityEntry], workspaceName: (UUID) -> String) -> String {
        var lines = ["date,workspace,operation,role,result,requested,completed,skipped,blocked,from,to,item_before,item_after,error"]
        let formatter = ISO8601DateFormatter()
        for entry in entries {
            let base = [formatter.string(from: entry.date), workspaceName(entry.workspaceID), entry.kind.rawValue, entry.role.rawValue,
                        entry.outcome.rawValue, "\(entry.requested)", "\(entry.completed)", "\(entry.skipped)", "\(entry.blocked)",
                        entry.sourceFolder?.path ?? "", entry.destinationFolder?.path ?? ""]
            if entry.items.isEmpty {
                lines.append((base + ["", "", entry.failure ?? ""]).map(field).joined(separator: ","))
            }
            for item in entry.items {
                lines.append((base + [item.original?.path ?? "", item.change == .trashed ? "Trash" : item.result.path, entry.failure ?? ""]).map(field).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func text(_ entry: ActivityEntry, workspace: String) -> String {
        var lines = [entry.title, "\(entry.date.formatted(date: .abbreviated, time: .standard)) · \(workspace)", entry.resultText]
        if let source = entry.sourceFolder { lines.append(source.path) }
        if let destination = entry.destinationFolder { lines.append("→ \(destination.path)") }
        for item in entry.items { lines.append("\(item.original?.path ?? "") → \(item.change == .trashed ? "Trash" : item.result.path)") }
        if let failure = entry.failure { lines.append(failure) }
        return lines.joined(separator: "\n")
    }

    /// Quotes a field and neutralizes spreadsheet formulas.
    static func field(_ value: String) -> String {
        var value = value
        if let first = value.first, "=+-@\t\r".contains(first) { value = "'" + value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
