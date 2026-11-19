import Observation

@MainActor
@Observable
final class MainWindowViewModel {
    private let logging: any Logging
    private var hasLoggedAppearance = false

    init(logging: any Logging) {
        self.logging = logging
    }

    func windowDidAppear() {
        guard !hasLoggedAppearance else { return }
        hasLoggedAppearance = true
        logging.log("Main window opened.", level: .info)
    }
}
