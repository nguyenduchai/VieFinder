import SwiftUI

/// SwiftUI App lifecycle and native Settings; the coordinator hosts browser views.
@main
@MainActor
struct CaseFinderApp: App {
    @State private var settingsViewModel: SettingsViewModel
    @State private var windows: WindowCoordinator
    @NSApplicationDelegateAdaptor(OperationApplicationDelegate.self) private var delegate

    init() {
        let settings = SettingsService()
        let logging = LoggingService(settings: settings)
        let coordinator = WindowCoordinator(library: WorkspaceLibrary(settings: settings), logging: MainWindowViewModel(logging: logging))
        _settingsViewModel = State(initialValue: SettingsViewModel(settings: settings, library: coordinator.library))
        _windows = State(initialValue: coordinator)
        delegate.windows = coordinator
    }

    var body: some Scene {
        Settings {
            SettingsView(viewModel: settingsViewModel)
                .preferredColorScheme(uiTestColorScheme)
        }
        .commands { AppCommands(windows: windows) }
    }

    private var uiTestColorScheme: ColorScheme? {
        #if DEBUG
        switch ProcessInfo.processInfo.environment["CASEFINDER_UI_TEST_APPEARANCE"] {
        case "light": .light
        case "dark": .dark
        default: nil
        }
        #else
        nil
        #endif
    }
}
