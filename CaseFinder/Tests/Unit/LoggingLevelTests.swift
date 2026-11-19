import Testing
@testable import CaseFinder

struct LoggingLevelTests {
    @Test(arguments: LoggingLevel.allCases)
    func thresholdFiltersTheCompleteSeverityMatrix(threshold: LoggingLevel) {
        let expected: [LoggingLevel]
        switch threshold {
        case .debug: expected = [.debug, .info, .error]
        case .info: expected = [.info, .error]
        case .error: expected = [.error]
        case .off: expected = []
        }

        for event in LoggingLevel.allCases {
            #expect(threshold.allows(event) == expected.contains(event))
        }
    }
}
