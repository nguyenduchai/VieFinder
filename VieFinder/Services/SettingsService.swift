import Foundation
import Observation
import CoreFoundation

enum ApplicationAppearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
}

/// Interface language. "System" follows macOS (System Settings › General › Language & Region);
/// the other choices override it for VieFinder only, starting the next time it opens.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system, english, vietnamese
    var id: Self { self }
    private static let key = "AppleLanguages"
    var code: String? {
        switch self { case .system: nil; case .english: "en"; case .vietnamese: "vi" }
    }
    static var current: AppLanguage {
        let stored = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] as? [String]
        switch stored?.first?.prefix(2) {
        case "en": return .english
        case "vi": return .vietnamese
        default: return .system
        }
    }
    func apply() {
        if let code { UserDefaults.standard.set([code], forKey: Self.key) }
        else { UserDefaults.standard.removeObject(forKey: Self.key) }
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, appearance, operations, storage, search, shortcuts, diagnostics
    var id: Self { self }
    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .appearance: String(localized: "Appearance")
        case .operations: String(localized: "File Operations")
        case .storage: String(localized: "Storage")
        case .search: String(localized: "Search & OCR")
        case .shortcuts: String(localized: "Shortcuts")
        case .diagnostics: String(localized: "Diagnostics")
        }
    }
    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .appearance: "rectangle.split.2x1"
        case .operations: "doc.on.doc"
        case .storage: "externaldrive"
        case .search: "text.viewfinder"
        case .shortcuts: "keyboard"
        case .diagnostics: "terminal"
        }
    }
}

/// Small preferences use the app's sandboxed UserDefaults domain.
/// UserDefaults owns persistence; no synchronous file IO is performed here.
@MainActor
@Observable
final class SettingsService {
    static let loggingLevelKey = "diagnostics.loggingLevel"

    enum Key {
        static let restore = "general.restorePreviousSession"
        static let layout = "workspace.defaultLayout"
        static let inspector = "workspace.defaultInspectorVisible"
        static let shelf = "workspace.defaultShelfVisible"
        static let policy = "workspace.defaultStoragePolicy"
        static let appearance = "appearance.mode"
        static let view = "browser.defaultViewMode"
        static let hidden = "browser.defaultShowHiddenFiles"
        static let verify = "transfers.verifyRegularCopies"
        static let hash = "hash.defaultAlgorithm"
        static let search = "search.defaultMode"
        static let activityRetention = "activity.retentionDays"
    }

    private let defaults: UserDefaults

    var restorePreviousSession: Bool { didSet { save(restorePreviousSession, oldValue, Key.restore) } }
    var defaultLayout: PaneLayout { didSet { save(defaultLayout.rawValue, oldValue.rawValue, Key.layout) } }
    var defaultInspectorVisible: Bool { didSet { save(defaultInspectorVisible, oldValue, Key.inspector) } }
    var defaultShelfVisible: Bool { didSet { save(defaultShelfVisible, oldValue, Key.shelf) } }
    var defaultStoragePolicy: StoragePolicy { didSet { save(defaultStoragePolicy.rawValue, oldValue.rawValue, Key.policy) } }
    var appearance: ApplicationAppearance { didSet { save(appearance.rawValue, oldValue.rawValue, Key.appearance) } }
    var defaultViewMode: BrowserViewMode { didSet { save(defaultViewMode.rawValue, oldValue.rawValue, Key.view) } }
    var defaultShowHiddenFiles: Bool { didSet { save(defaultShowHiddenFiles, oldValue, Key.hidden) } }
    var verifyRegularCopies: Bool { didSet { save(verifyRegularCopies, oldValue, Key.verify) } }
    var defaultHashAlgorithm: HashAlgorithm { didSet { save(defaultHashAlgorithm.rawValue, oldValue.rawValue, Key.hash) } }
    var defaultSearchMode: WorkspaceSearchMode { didSet { save(defaultSearchMode.rawValue, oldValue.rawValue, Key.search) } }
    /// Days the local Activity Log keeps entries.
    var activityRetentionDays: Int { didSet { if oldValue != activityRetentionDays { defaults.set(activityRetentionDays, forKey: Key.activityRetention) } } }
    static let activityRetentionChoices = [30, 90, 180, 365]

    var loggingLevel: LoggingLevel {
        didSet {
            guard oldValue != loggingLevel else { return }
            defaults.set(loggingLevel.rawValue, forKey: Self.loggingLevelKey)
        }
    }

    init(defaults: UserDefaults? = nil) {
        let defaults = defaults ?? Self.applicationDefaults()
        self.defaults = defaults
        let storedLevel = defaults.string(forKey: Self.loggingLevelKey)
        loggingLevel = storedLevel.flatMap(LoggingLevel.init(rawValue:)) ?? .info
        restorePreviousSession = Self.boolean(defaults, Key.restore, fallback: true)
        defaultLayout = Self.choice(defaults, Key.layout, fallback: .verticalSplit)
        defaultInspectorVisible = Self.boolean(defaults, Key.inspector, fallback: true)
        defaultShelfVisible = Self.boolean(defaults, Key.shelf, fallback: true)
        defaultStoragePolicy = Self.choice(defaults, Key.policy, fallback: .localOnly)
        appearance = Self.choice(defaults, Key.appearance, fallback: .system)
        defaultViewMode = Self.choice(defaults, Key.view, fallback: .list)
        defaultShowHiddenFiles = Self.boolean(defaults, Key.hidden, fallback: false)
        verifyRegularCopies = Self.boolean(defaults, Key.verify, fallback: false)
        defaultHashAlgorithm = Self.choice(defaults, Key.hash, fallback: .sha256)
        defaultSearchMode = Self.choice(defaults, Key.search, fallback: .filenames)
        let retention = defaults.integer(forKey: Key.activityRetention)
        activityRetentionDays = Self.activityRetentionChoices.contains(retention) ? retention : 90
    }

    private static func applicationDefaults() -> UserDefaults {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["CASEFINDER_UI_TEST_WORKSPACE_ID"], UUID(uuidString: id) != nil,
           let suite = UserDefaults(suiteName: AppIdentity.loggingSubsystem + ".uitests." + id) { return suite }
        #endif
        return .standard
    }

    /// Only new Workspaces consume defaults. Decoded records remain authoritative.
    func makeWorkspace(name: String) -> Workspace {
        var workspace = Workspace.documents(name: name)
        workspace.layout = defaultLayout
        workspace.inspectorVisible = defaultInspectorVisible
        workspace.shelfVisible = defaultShelfVisible
        workspace.storagePolicy = defaultStoragePolicy
        for i in workspace.panes.indices {
            let tab = SavedBrowserTab(viewMode: defaultViewMode, showHiddenFiles: defaultShowHiddenFiles)
            workspace.panes[i].tabs = [tab]
            workspace.panes[i].activeTabID = tab.id
        }
        return workspace
    }

    private func save<T: Equatable>(_ value: T, _ old: T, _ key: String) {
        if value != old { defaults.set(value, forKey: key) }
    }
    private static func choice<T: RawRepresentable>(_ defaults: UserDefaults, _ key: String, fallback: T) -> T where T.RawValue == String {
        guard let raw = defaults.object(forKey: key) as? String, let value = T(rawValue: raw) else { return fallback }
        return value
    }
    private static func boolean(_ defaults: UserDefaults, _ key: String, fallback: Bool) -> Bool {
        guard let value = defaults.object(forKey: key), CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID(),
              let value = value as? Bool else { return fallback }
        return value
    }
}
