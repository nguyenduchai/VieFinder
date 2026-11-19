import Foundation

enum AppIdentity {
    /// Product naming stays in Xcode build settings and generated bundle metadata.
    static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? ProcessInfo.processInfo.processName
    }

    static var loggingSubsystem: String {
        Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
    }

    static let mainWindowID = "main"
}
