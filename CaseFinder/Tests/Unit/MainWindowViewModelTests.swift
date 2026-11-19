import Testing
@testable import CaseFinder

@MainActor
struct MainWindowViewModelTests {
    @Test func constructingTheViewModelHasNoSideEffects() {
        let logging = RecordingLogger()
        _ = MainWindowViewModel(logging: logging)
        #expect(logging.events.isEmpty)
    }

    @Test func repeatedAppearancesLogOnlyOnce() throws {
        let logging = RecordingLogger()
        let viewModel = MainWindowViewModel(logging: logging)
        viewModel.windowDidAppear()
        viewModel.windowDidAppear()

        #expect(logging.events.count == 1)
        let event = try #require(logging.events.first)
        #expect(event.level == .info)
        #expect(event.message == "Main window opened.")
    }
}

@MainActor
private final class RecordingLogger: Logging {
    struct Event {
        let message: String
        let level: LoggingLevel
    }

    private(set) var events: [Event] = []

    func log(_ message: String, level: LoggingLevel) {
        events.append(Event(message: message, level: level))
    }
}
