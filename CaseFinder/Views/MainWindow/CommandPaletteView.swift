import SwiftUI

struct CommandPaletteView: View {
    let commands: [WorkspaceCommand]
    let choose: (WorkspaceCommand) -> Void
    let close: () -> Void
    @State private var query = ""
    @State private var selection: WorkspaceCommand?
    @FocusState private var focused: Bool
    private var matches: [WorkspaceCommand] {
        commands.filter { query.isEmpty || $0.title.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "command").foregroundStyle(.secondary)
                TextField("Search available commands", text: $query)
                    .textFieldStyle(.roundedBorder).focused($focused).accessibilityIdentifier("commandQuery")
                    .onSubmit { if let command = selection ?? matches.first { choose(command) } }
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            }
            List(matches, selection: $selection) { command in
                Button { choose(command) } label: {
                    Label(command.title, systemImage: command.symbol).frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).tag(command).accessibilityIdentifier("command-" + command.rawValue)
            }.frame(height: 300).accessibilityElement(children: .contain).accessibilityIdentifier("commandResults")
            Text("Commands follow this window's active pane. Existing file, Evidence and storage checks still apply.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(16).frame(width: 560)
            .onAppear { focused = true }
            .onChange(of: query) { _, _ in selection = matches.first }
    }
}
