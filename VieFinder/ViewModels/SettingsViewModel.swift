import Observation
import Foundation

@MainActor
@Observable
final class SettingsViewModel {
    private let settings: SettingsService
    private let library: WorkspaceLibrary?
    var section: SettingsSection? = .general
    var showsIndexManager = false
    var selectedIndexWorkspaceID: UUID?
    private(set) var indexedDocuments: [OCRDocumentSummary] = []
    private(set) var indexMessage: String?
    private(set) var isLoadingIndex = false
    private(set) var isClearingIndex = false
    var showsIndexClearConfirmation = false
    private(set) var indexClearCandidate: Workspace?
    private var indexRequestID: UUID?
    @ObservationIgnored private(set) var indexClearTask: Task<Void, Never>?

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
    var defaultHashAlgorithm: HashAlgorithm { get { settings.defaultHashAlgorithm } set { settings.defaultHashAlgorithm = newValue } }
    var defaultStoragePolicy: StoragePolicy { get { settings.defaultStoragePolicy } set { settings.defaultStoragePolicy = newValue } }
    var defaultSearchMode: WorkspaceSearchMode { get { settings.defaultSearchMode } set { settings.defaultSearchMode = newValue } }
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
    var canOpenIndexManager: Bool {
        library?.isReady == true && library?.isTerminating == false && library?.hasPendingInteraction == false
    }
    var canManageIndex: Bool {
        canOpenIndexManager &&
        !isClearingIndex && !isLoadingIndex && workspaces.contains { $0.id == selectedIndexWorkspaceID }
    }

    func openIndexManager() {
        guard canOpenIndexManager else { return }
        // Settings focus clears the coordinator's key browser. The validated
        // active window record survives that focus change; presentation models
        // also include a hidden launch placeholder and are not a selection source.
        selectedIndexWorkspaceID = library?.windows.first(where: { $0.id == library?.activeWindowID })?.workspaceID ?? workspaces.first?.id
        showsIndexManager = true
    }

    func loadIndex() async {
        let request = UUID(); indexRequestID = request
        isLoadingIndex = false
        indexedDocuments = []; indexMessage = nil
        guard let library, let id = selectedIndexWorkspaceID, workspaces.contains(where: { $0.id == id }) else { return }
        isLoadingIndex = true
        defer { if indexRequestID == request { isLoadingIndex = false } }
        do {
            let documents = try await library.ocrIndex.documents(in: id)
            guard indexRequestID == request, !Task.isCancelled else { return }
            indexedDocuments = documents
        } catch is CancellationError { }
        catch { if indexRequestID == request { indexMessage = String(localized: "Unable to read the index: \(error.localizedDescription)") } }
    }

    func requestIndexClear() {
        guard canManageIndex, let library, let candidate = workspaces.first(where: { $0.id == selectedIndexWorkspaceID }),
              library.operationSession.begin() else { return }
        // Capture the reviewed Workspace and hold admission through confirmation
        // and actual actor settlement. Settings focus cannot retarget the clear.
        indexClearCandidate = candidate; showsIndexClearConfirmation = true
    }

    func cancelIndexClear() {
        guard !isClearingIndex, indexClearCandidate != nil else { return }
        indexClearCandidate = nil; showsIndexClearConfirmation = false
        library?.operationSession.end()
    }

    func confirmIndexClear() {
        guard let library, let candidate = indexClearCandidate, !isClearingIndex else { return }
        isClearingIndex = true; showsIndexClearConfirmation = false
        indexClearTask = Task {
            defer { isClearingIndex = false; indexClearCandidate = nil; library.operationSession.end(); indexClearTask = nil }
            do {
                try await library.ocrIndex.clear(candidate.id)
                indexedDocuments = []; indexMessage = String(localized: "Cleared the OCR index of “\(candidate.name)”. Source documents are unchanged.")
            } catch { indexMessage = String(localized: "Unable to clear the index: \(error.localizedDescription)") }
        }
    }

    var loggingLevel: LoggingLevel {
        get { settings.loggingLevel }
        set { settings.loggingLevel = newValue }
    }
}
