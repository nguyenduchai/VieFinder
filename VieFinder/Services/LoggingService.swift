import OSLog

@MainActor
protocol Logging {
    func log(_ message: String, level: LoggingLevel)
}

/// Apple Unified Logging is local and already handles buffering and retention.
/// Keep interpolated messages private; never log document content or paths.
@MainActor
final class LoggingService: Logging {
    /// Fixed threshold: informational messages and errors are kept, debug messages are not.
    static let threshold = LoggingLevel.info
    private let logger = Logger(subsystem: AppIdentity.loggingSubsystem, category: "application")

    func log(_ message: String, level: LoggingLevel) {
        guard Self.threshold.allows(level) else { return }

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
