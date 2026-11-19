import OSLog

@MainActor
protocol Logging {
    func log(_ message: String, level: LoggingLevel)
}

/// Apple Unified Logging is local and already handles buffering and retention.
/// Keep interpolated messages private; never log document content or paths.
@MainActor
final class LoggingService: Logging {
    private let settings: SettingsService
    private let logger: Logger

    init(settings: SettingsService) {
        self.settings = settings
        logger = Logger(subsystem: AppIdentity.loggingSubsystem, category: "application")
    }

    func log(_ message: String, level: LoggingLevel) {
        guard settings.loggingLevel.allows(level) else { return }

        switch level {
        case .debug:
            logger.debug("\(message, privacy: .private)")
        case .info:
            logger.info("\(message, privacy: .private)")
        case .error:
            logger.error("\(message, privacy: .private)")
        case .off:
            break
        }
    }
}
