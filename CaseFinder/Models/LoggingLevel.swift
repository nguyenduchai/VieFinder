/// Development diagnostics only; this is not a file-operation or evidence log.
enum LoggingLevel: String, CaseIterable, Identifiable, Sendable {
    case debug
    case info
    case error
    case off

    var id: Self { self }

    var title: String {
        switch self {
        case .debug: "Debug"
        case .info: "Info"
        case .error: "Error"
        case .off: "Off"
        }
    }

    func allows(_ eventLevel: Self) -> Bool {
        guard self != .off, eventLevel != .off else { return false }
        return eventLevel.priority >= priority
    }

    private var priority: Int {
        switch self {
        case .debug: 0
        case .info: 1
        case .error: 2
        case .off: 3
        }
    }
}
