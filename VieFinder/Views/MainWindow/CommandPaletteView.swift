import SwiftUI

/// Quick Open (⌃⌘P): jump to a Workspace, recent folder, open tab or favorite,
/// or type ">" to list only the commands available for the active pane.
struct CommandPaletteView: View {
    let commands: [WorkspaceCommand]
    var locations: [QuickOpenLocation] = []
    let choose: (WorkspaceCommand) -> Void
    var chooseLocation: (QuickOpenLocation) -> Void = { _ in }
    let close: () -> Void

    private enum Row: Hashable { case location(QuickOpenLocation), command(WorkspaceCommand) }

    @State private var query = ""
    @State private var selection: Row?
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var commandMode: Bool { trimmed.hasPrefix(">") }
    private var needle: String { commandMode ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed }
    private var locationMatches: [QuickOpenLocation] {
        commandMode ? [] : locations.filter { ($0.title + " " + $0.detail).vieFinderMatches(needle) }
    }
    private var matches: [WorkspaceCommand] { commands.filter { $0.title.vieFinderMatches(needle) } }
    private var rows: [Row] { locationMatches.map(Row.location) + matches.map(Row.command) }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: commandMode ? "chevron.right" : "magnifyingglass").foregroundStyle(.secondary)
                TextField("Open a folder, tab or Workspace — type > for commands", text: $query)
                    .textFieldStyle(.roundedBorder).focused($focused).accessibilityIdentifier("commandQuery")
                    .onSubmit { if let row = selection ?? rows.first { perform(row) } }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            }
            List(selection: $selection) {
                ForEach(QuickOpenLocation.Group.allCases, id: \.self) { group in
                    let items = locationMatches.filter { $0.group == group }
                    if !items.isEmpty {
                        Section(group.title) {
                            ForEach(items) { location in
                                Button { chooseLocation(location) } label: {
                                    HStack {
                                        Label(location.title, systemImage: location.symbol)
                                        Spacer(minLength: 12)
                                        Text(location.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).tag(Row.location(location))
                                .accessibilityIdentifier("quickOpen-\(group.rawValue)-\(location.title)")
                            }
                        }
                    }
                }
                if !matches.isEmpty {
                    Section("Commands") {
                        ForEach(matches) { command in
                            Button { choose(command) } label: {
                                Label(command.title, systemImage: command.symbol).frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).tag(Row.command(command)).accessibilityIdentifier("command-" + command.rawValue)
                        }
                    }
                }
            }
            .frame(height: 340).accessibilityElement(children: .contain).accessibilityIdentifier("commandResults")
            .overlay {
                if rows.isEmpty {
                    Text("No matches for “\(needle)”.").foregroundStyle(.secondary).allowsHitTesting(false)
                }
            }
            Text("Return opens the selection in this window's active pane. Type > to show only commands. Existing file, Evidence and storage checks still apply.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16).frame(width: 600)
        .onAppear { focused = true; selection = rows.first }
        .onChange(of: query) { _, _ in selection = rows.first }
    }

    private func perform(_ row: Row) {
        switch row {
        case .location(let location): chooseLocation(location)
        case .command(let command): choose(command)
        }
    }

    private func move(_ offset: Int) {
        guard !rows.isEmpty else { return }
        let index = selection.flatMap { rows.firstIndex(of: $0) } ?? -1
        selection = rows[min(max(index + offset, 0), rows.count - 1)]
    }
}

/// Go to Folder (⌘⇧G): type a path or part of a folder name. Suggestions are
/// limited to folders this window already knows; a typed path is validated as usual.
struct GoToFolderView: View {
    let suggestions: [FolderSuggestion]
    let paneNumber: Int
    let choose: (GoToFolderChoice) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var selection: FolderSuggestion.Source?
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var looksLikePath: Bool { trimmed.hasPrefix("/") || trimmed.hasPrefix("~") || trimmed.hasPrefix("file:") }
    private var matches: [FolderSuggestion] {
        Array(suggestions.filter { ($0.title + " " + $0.path).vieFinderMatches(trimmed) }.prefix(8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Go to Folder").font(.headline)
                Spacer()
                Text("Opens in Pane \(paneNumber)").font(.caption).foregroundStyle(.secondary)
            }
            TextField("Type a path, ~/…, or part of a folder name", text: $query)
                .textFieldStyle(.roundedBorder).focused($focused).accessibilityIdentifier("goToFolderPath")
                .onSubmit(submit)
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.tab) {
                    guard let current = matches.first(where: { $0.id == selection }) ?? matches.first else { return .ignored }
                    query = current.path + "/"; return .handled
                }
            List(matches, selection: $selection) { suggestion in
                Button { choose(.suggestion(suggestion.source)) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: suggestion.symbol).foregroundStyle(.tint).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(suggestion.title).fontWeight(.medium).lineLimit(1)
                            Text(suggestion.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        }
                        Spacer(minLength: 8)
                        Text(suggestion.note).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).tag(suggestion.source)
            }
            .frame(height: 300).accessibilityIdentifier("goToFolderSuggestions")
            .overlay {
                if matches.isEmpty {
                    Text(trimmed.isEmpty ? String(localized: "No folders visited yet. Type a path.") :
                            String(localized: "No suggestion. Return opens the typed path; macOS asks for access if VieFinder has none yet."))
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding().allowsHitTesting(false)
                }
            }
            HStack {
                Text("↑↓ select · Tab complete · Return open · Esc cancel").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Open", action: submit).keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty && matches.isEmpty).accessibilityIdentifier("goToFolderOpen")
            }
        }
        .padding(18).frame(width: 600)
        .onAppear { focused = true; selection = matches.first?.id }
        .onChange(of: query) { _, _ in selection = looksLikePath ? nil : matches.first?.id }
    }

    private func submit() {
        if let selection, matches.contains(where: { $0.id == selection }) { choose(.suggestion(selection)) }
        else if !looksLikePath, let first = matches.first { choose(.suggestion(first.source)) }
        else if !trimmed.isEmpty { choose(.typed(trimmed)) }
    }

    private func move(_ offset: Int) {
        guard !matches.isEmpty else { return }
        let index = selection.flatMap { id in matches.firstIndex { $0.id == id } } ?? -1
        selection = matches[min(max(index + offset, 0), matches.count - 1)].id
    }
}
