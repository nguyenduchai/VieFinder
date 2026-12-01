import Observation
import Foundation

@MainActor
@Observable
final class SettingsViewModel {
    private let settings: SettingsService
    private let library: WorkspaceLibrary?
    var section: SettingsSection? = .general

    init(settings: SettingsService, library: WorkspaceLibrary? = nil) {
        self.settings = settings; self.library = library
    }

    var restorePreviousSession: Bool { get { settings.restorePreviousSession } set { settings.restorePreviousSession = newValue } }
    var defaultLayout: PaneLayout { get { settings.defaultLayout } set { settings.defaultLayout = newValue } }
    var defaultInspectorVisible: Bool { get { settings.defaultInspectorVisible } set { settings.defaultInspectorVisible = newValue } }
    var defaultShelfVisible: Bool { get { settings.defaultShelfVisible } set { settings.defaultShelfVisible = newValue } }
    var appearance: ApplicationAppearance { get { settings.appearance } set { settings.appearance = newValue } }
    var defaultViewMode: BrowserViewMode { get { settings.defaultViewMode } set { settings.defaultViewMode = newValue } }
    var defaultShowHiddenFiles: Bool { get { settings.defaultShowHiddenFiles } set { settings.defaultShowHiddenFiles = newValue } }
    var verifyRegularCopies: Bool { get { settings.verifyRegularCopies } set { settings.verifyRegularCopies = newValue } }
    var defaultStoragePolicy: StoragePolicy { get { settings.defaultStoragePolicy } set { settings.defaultStoragePolicy = newValue } }
    var activityRetentionDays: Int {
        get { settings.activityRetentionDays }
        set { settings.activityRetentionDays = newValue; library?.activity.retentionDays = newValue }
    }
    var activityEntryCount: Int { library?.activity.entries.count ?? 0 }
    var showsActivityClearConfirmation = false
    func clearActivityLog() { library?.activity.clear(); showsActivityClearConfirmation = false }
    /// The interface language chosen in Settings; it applies the next time VieFinder opens.
    var appLanguage: AppLanguage = AppLanguage.current { didSet { appLanguage.apply() } }
    let launchLanguage = AppLanguage.current

    var workspaces: [Workspace] { library?.workspaces ?? [] }
    var maximumConcurrentTransfers: Int { library?.transfers.maximumConcurrentTransfers ?? 2 }
}
