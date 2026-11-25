import AppKit
import UniformTypeIdentifiers
import Observation

struct FileNamePrompt: Identifiable {
    let id = UUID()
    let source: URL?
    let directory: URL
    var name: String
    var title: String { source == nil ? String(localized: "New Folder") : String(localized: "Rename") }
}

@MainActor
@Observable
final class FileOperationsViewModel {
    let browser: FileBrowserViewModel
    private let service: any FileOperationsProviding
    private let copyVerification: @MainActor () -> HashAlgorithm?
    private let access: any FolderAccessProviding
    private let clipboard: FileClipboardService
    private let session: FileOperationSession
    private let transfers: TransferManager?
    private var transferActivities = 0
    let evidence: EvidenceProtection
    private let evidenceGuard: EvidenceAccessGuard
    private let evidenceCopy: any EvidenceCopyProviding
    private let policyService: StoragePolicyService?
    private let nativeWindow: @MainActor () -> NSWindow?
    private var pendingEvidence: Task<VerificationRecord, Never>?
    var markEvidenceAction: (@MainActor (URL) async throws -> Void)?
    private(set) var verificationRecords: [VerificationRecord] = []
    private(set) var verificationStage: VerificationStage?
    private(set) var verificationProgress: HashProgress?
    private let unavailableVolume: @MainActor (URL) -> URL?
    private var activeOperations: [FileOperation] = []
    private var pendingOperation: Task<FileOperationResult, Error>?
    private var disconnectedFailure: BrowserFailure?
    private let allowsOperations: @MainActor () -> Bool
    var transferContextAvailable: (@MainActor () -> Bool)?
    var transferOrigin = String(localized: "Originating pane")
    var didEnqueueTransfers: (@MainActor () -> Void)?
    var didFinish: (@MainActor ([FileOperation]) async -> Void)?
    var willPresentConflict: (@MainActor () -> Void)?
    /// The Activity Log and the Workspace this pane belongs to.
    var activity: ActivityJournal?
    var activityWorkspaceID: UUID?
    private var conflictContinuation: CheckedContinuation<ConflictDecision, Never>?
    private(set) var isBusy = false
    private(set) var isChoosingDestination = false
    private(set) var conflict: FileConflict?
    private(set) var status = ""
    var namePrompt: FileNamePrompt?
    var trashSelection: [URL] = []
    var showTrashConfirmation = false
    var dropPreview = ""

    var isAvailable: Bool { allowsOperations() && !session.isBusy && !isBusy && !isChoosingDestination && namePrompt == nil && !browser.isLoading && !browser.isChoosingFolder && !browser.isRequestingDownload && browser.unavailableVolumeURL == nil }
    var canTransfer: Bool {
        let visible: Bool
        if let _ = transfers { visible = transferContextAvailable?() ?? true }
        else { visible = true } // Preserve legacy background-pane batches without a queue.
        return allowsOperations() && visible && (transfers?.canEnqueue ?? !session.isBusy) && !isBusy && !isChoosingDestination && namePrompt == nil && !browser.isLoading && !browser.isChoosingFolder && !browser.isRequestingDownload && browser.unavailableVolumeURL == nil
    }
    var canPasteTransfer: Bool { canTransfer && browser.currentURL.map { evidence.source(containing: $0) == nil } == true }
    var canMoveTransfer: Bool { canTransfer && !selectedURLs.isEmpty && !selectedURLs.contains(where: evidence.intersects) }
    var navigationLocked: Bool { browser.isRequestingDownload || isBusy || isChoosingDestination || namePrompt != nil }
    var selectedURLs: [URL] { browser.items.filter { browser.selection.contains($0.id) }.map(\.url) }

    var canWriteCurrentFolder: Bool { isAvailable && browser.currentURL.map { evidence.source(containing: $0) == nil } == true }
    var canRemoveSelection: Bool { isAvailable && !selectedURLs.isEmpty && !selectedURLs.contains(where: evidence.intersects) }
    var canDuplicateSelection: Bool { canTransfer && !selectedURLs.isEmpty && selectedURLs.allSatisfy { evidence.source(containing: $0.deletingLastPathComponent()) == nil } }
    var canCopyAsEvidence: Bool {
        let items = browser.items.filter { browser.selection.contains($0.id) }
        return isAvailable && !items.isEmpty && items.allSatisfy { !$0.isDirectory && !$0.isPackage && !$0.isSymbolicLink && !$0.metadataUnavailable && $0.canReadContent }
    }
    var evidenceFolder: URL? {
        let selected = browser.items.filter { browser.selection.contains($0.id) }
        if selected.isEmpty { return browser.currentURL }
        return selected.count == 1 && selected[0].isBrowsableDirectory ? selected[0].url : nil
    }
    var canMarkEvidence: Bool { isAvailable && markEvidenceAction != nil && evidenceFolder.map { evidence.source(containing: $0) == nil } == true }

    init(browser: FileBrowserViewModel, service: any FileOperationsProviding,
         access: any FolderAccessProviding, clipboard: FileClipboardService,
         session: FileOperationSession = FileOperationSession(), transfers: TransferManager? = nil,
         evidence: EvidenceProtection = EvidenceProtection(), evidenceGuard: EvidenceAccessGuard? = nil,
         evidenceCopy: (any EvidenceCopyProviding)? = nil, policyService: StoragePolicyService? = nil,
         nativeWindow: @escaping @MainActor () -> NSWindow? = { nil },
         unavailableVolume: @escaping @MainActor (URL) -> URL? = { _ in nil }, allowsOperations: @escaping @MainActor () -> Bool = { true },
         copyVerification: @escaping @MainActor () -> HashAlgorithm? = { nil }) {
        self.browser = browser; self.service = service; self.access = access; self.clipboard = clipboard
        self.session = session; self.transfers = transfers
        self.evidence = evidence; self.evidenceGuard = evidenceGuard ?? EvidenceAccessGuard(protection: evidence)
        self.evidenceCopy = evidenceCopy ?? EvidenceCopyService(operations: service)
        self.policyService = policyService; self.nativeWindow = nativeWindow
        self.unavailableVolume = unavailableVolume
        self.allowsOperations = allowsOperations
        self.copyVerification = copyVerification
    }

    func copySelection(cut: Bool) {
        guard canTransfer, !selectedURLs.isEmpty, !cut || canMoveTransfer else { return }
        clipboard.write(selectedURLs, cut: cut)
        status = cut ? String(localized: "\(selectedURLs.count) items ready to move with Paste.") : String(localized: "\(selectedURLs.count) items ready to copy with Paste.")
    }

    func paste() async {
        guard canPasteTransfer, let directory = browser.currentURL else { return }
        let contents = clipboard.read()
        guard !contents.urls.isEmpty else { status = String(localized: "The clipboard contains no files."); return }
        await run(contents.urls.map { contents.isCut ? .move($0, to: directory) : .copy($0, to: directory) }, consumesCut: contents.isCut)
    }

    func chooseDestination(move: Bool) async {
        guard canTransfer, !selectedURLs.isEmpty, !move || canMoveTransfer else { return }
        let sources = selectedURLs
        isChoosingDestination = true
        let selected = await access.chooseDestination(startingAt: browser.currentURL, move: move)
        isChoosingDestination = false
        guard let selected else { return }
        await run(sources.map { move ? .move($0, to: selected) : .copy($0, to: selected) })
    }

    func promptForName(rename: Bool) {
        guard isAvailable, let directory = browser.currentURL else { return }
        if rename {
            guard canRemoveSelection, selectedURLs.count == 1, let source = selectedURLs.first else { return }
            namePrompt = FileNamePrompt(source: source, directory: directory, name: source.lastPathComponent)
        } else { guard canWriteCurrentFolder else { return }; namePrompt = FileNamePrompt(source: nil, directory: directory, name: String(localized: "New Folder")) }
    }

    func submitName(_ prompt: FileNamePrompt) async {
        namePrompt = nil
        await run([prompt.source.map { .rename($0, name: prompt.name) } ?? .newFolder(prompt.directory, name: prompt.name)])
    }

    func duplicate() async { guard canDuplicateSelection else { return }; await run(selectedURLs.map { .duplicate($0) }) }
    func confirmTrash() {
        guard canRemoveSelection else { return }
        trashSelection = selectedURLs
        showTrashConfirmation = true
    }
    func moveConfirmedItemsToTrash() async {
        let urls = trashSelection
        trashSelection = []
        showTrashConfirmation = false
        await run(urls.map { .trash($0) })
    }

    func decideConflict(_ decision: ConflictDecision) {
        let continuation = conflictContinuation
        conflictContinuation = nil
        conflict = nil
        continuation?.resume(returning: decision)
    }

    func cancelConflictIfPending(_ id: UUID) {
        if conflict?.id == id { decideConflict(ConflictDecision(choice: .cancel, applyToAll: false)) }
    }

    func storageDidUnmount(_ root: URL) {
        guard isBusy, activeOperations.contains(where: { $0.storageURLs.contains { storageContains(root, $0) } }) else { return }
        disconnectedFailure = FileBrowserViewModel.volumeFailure(root, at: root)
        pendingOperation?.cancel()
        pendingEvidence?.cancel()
        if conflict != nil { decideConflict(ConflictDecision(choice: .cancel, applyToAll: false)) }
    }

    private func perform(_ operation: FileOperation, choice: ConflictChoice?, expected: FileEntryStamp?) async throws -> FileOperationResult {
        if let disconnectedFailure { throw disconnectedFailure }
        if let root = operation.storageURLs.compactMap(unavailableVolume).first {
            throw FileBrowserViewModel.volumeFailure(root, at: root)
        }
        let service = service
        let task = Task { try await service.perform(operation, choice: choice, expected: expected) }
        pendingOperation = task
        defer { pendingOperation = nil }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    func previewDrop(_ urls: [URL], to destination: URL, forceCopy: Bool) async throws -> DropAction {
        if let root = (urls + [destination]).compactMap(unavailableVolume).first { throw FileBrowserViewModel.volumeFailure(root, at: root) }
        try await evidenceGuard.authorize(.copy(urls.first ?? destination, to: destination), destination: nil)
        let force = await evidenceGuard.forcesCopy(urls)
        return try await service.dropAction(for: urls, to: destination, forceCopy: forceCopy || force)
    }

    func drop(_ urls: [URL], to destination: URL, action: DropAction) async {
        dropPreview = ""
        await run(FilenameConflictResolver.independentSources(urls).map {
            action == .move ? .move($0, to: destination) : .copy($0, to: destination)
        })
    }


    func markEvidenceSource(currentFolder: Bool = false) async {
        guard isAvailable, let url = currentFolder ? browser.currentURL : evidenceFolder, let action = markEvidenceAction else { return }
        do { try await action(url) }
        catch { browser.failure = BrowserFailure(title: String(localized: "Unable to protect Evidence Source"), reason: error.localizedDescription, url: url) }
    }

    func copyAsEvidence() async {
        guard canCopyAsEvidence else { return }
        let sources = selectedURLs
        isChoosingDestination = true
        let destination = await access.chooseDestination(startingAt: browser.currentURL, move: false)
        isChoosingDestination = false
        guard let destination else { return }
        await verifyCopies(sources, to: destination)
    }

    /// Also used by deterministic integration tests after the native destination grant.
    func verifyCopies(_ sources: [URL], to destination: URL) async {
        guard isAvailable, !sources.isEmpty, session.begin() else { return }
        isBusy = true; browser.operationsInProgress = true
        activeOperations = sources.map { .copy($0, to: destination) }
        disconnectedFailure = nil; verificationRecords = []; browser.failure = nil
        evidenceRememberedChoice = nil; evidenceConflictDestinations = []
        let scopes = (sources + [destination]).filter { $0.startAccessingSecurityScopedResource() }
        defer {
            scopes.forEach { $0.stopAccessingSecurityScopedResource() }
            verificationStage = nil; verificationProgress = nil; pendingEvidence = nil
            activeOperations = []; isBusy = false; browser.operationsInProgress = false; session.end()
        }
        let service = evidenceCopy
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown") + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown") + ")"
        for source in sources {
            let task = Task { [self] in
                await service.copy(source, to: destination, version: version, conflict: { [self] item in
                    return await self.evidenceConflict(item)
                }, progress: { [self] stage, value in
                    await self.updateVerification(stage, value)
                })
            }
            // Conflict state is managed on MainActor, shared with the normal operation sheet.
            pendingEvidence = task
            let record = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            verificationRecords.append(record)
            if record.status == .failed || record.status == .cancelled { break }
        }
        evidenceRememberedChoice = nil
        let verified = verificationRecords.filter { $0.status == .verified }.count
        status = String(localized: "\(verified) verified, \(verificationRecords.count - verified) not verified.")
        if let activity, let activityWorkspaceID, !verificationRecords.isEmpty {
            let failedRecord = verificationRecords.first { $0.status == .failed || $0.status == .cancelled }
            activity.record(ActivityEntry(workspaceID: activityWorkspaceID, kind: .evidenceCopy, requested: sources.count,
                completed: verificationRecords.filter(\.copyCommitted).count,
                failure: failedRecord.map { $0.detail.isEmpty ? $0.status.localizedTitle : $0.detail },
                sourceFolder: sources.first?.deletingLastPathComponent(), destinationFolder: destination,
                notes: verificationRecords.filter { $0.status != .verified }.map { "\($0.source.lastPathComponent): \($0.status.localizedTitle)" },
                verified: verified, algorithm: "SHA-256"))
        }
        let operations = activeOperations
        await browser.refreshAfterOperations(); await didFinish?(operations)
        if let disconnectedFailure { browser.failure = disconnectedFailure }
    }

    private var evidenceRememberedChoice: ConflictChoice?
    private var evidenceConflictDestinations: Set<URL> = []
    private func evidenceConflict(_ item: FileConflict) async -> ConflictDecision {
        if let remembered = evidenceRememberedChoice, !evidenceConflictDestinations.contains(item.destination),
           remembered != .replace || item.canReplace {
            evidenceConflictDestinations.insert(item.destination)
            return ConflictDecision(choice: remembered, applyToAll: true)
        }
        evidenceConflictDestinations.insert(item.destination)
        willPresentConflict?(); conflict = item
        let decision = await withCheckedContinuation { conflictContinuation = $0 }
        if decision.applyToAll { evidenceRememberedChoice = decision.choice }
        return decision
    }
    private func updateVerification(_ stage: VerificationStage, _ value: HashProgress?) {
        verificationStage = stage; verificationProgress = value
        status = stage.localizedTitle + "…"
    }
    func cancelVerification() {
        pendingEvidence?.cancel()
        if conflict != nil { decideConflict(ConflictDecision(choice: .cancel, applyToAll: false)) }
    }

    func exportVerification(_ format: VerificationReportFormat) async {
        guard isAvailable, !verificationRecords.isEmpty, let window = nativeWindow() else { return }
        let records = verificationRecords
        isChoosingDestination = true
        defer { isChoosingDestination = false }
        let panel = NSSavePanel()
        panel.canCreateDirectories = false
        panel.allowedContentTypes = [format == .txt ? .plainText : .commaSeparatedText]
        panel.nameFieldStringValue = String(localized: "Verification Report.") + format.rawValue
        let response = await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        guard response == .OK, let url = panel.url, session.begin() else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() }; session.end() }
        do {
            try await VerificationReportService().write(records, format: format, to: url, guardService: evidenceGuard, policy: policyService)
            status = String(localized: "Verification report exported.")
        } catch { browser.failure = BrowserFailure(title: String(localized: "Unable to export verification report"), reason: error.localizedDescription, url: url) }
    }

    private func runTransfers(_ operations: [FileOperation], consumesCut: Bool, manager: TransferManager,
                              using service: any FileOperationsProviding) async {
        guard canTransfer, !operations.isEmpty else { return }
        status = String(localized: "Queued…"); browser.failure = nil
        isBusy = true; browser.operationsInProgress = true
        // One conflict decision set per submitted batch. The manager serializes native sheets.
        let decisions = TransferBatchDecisions()
        let journal = TransferBatchJournal()
        // Snapshot preferences once at submission; waiting work and Retry retain
        // their reviewed behavior even if Settings changes in another window.
        let transferService: any FileOperationsProviding
        if let algorithm = copyVerification() { transferService = CopyVerificationService(base: service, algorithm: algorithm) }
        else { transferService = service }
        let ids = await manager.enqueue(operations, service: transferService, origin: transferOrigin, validate: { [self] operation in
            if let root = operation.storageURLs.compactMap(unavailableVolume).first {
                throw FileBrowserViewModel.volumeFailure(root, at: root)
            }
        }, canPresent: { [self] in !isChoosingDestination && conflict == nil && allowsOperations() && (transferContextAvailable?() ?? true) }, conflict: { [self] item in
            if let remembered = decisions.remembered, !decisions.reviewed.contains(item.destination),
               remembered != .replace || item.canReplace {
                decisions.reviewed.insert(item.destination)
                return ConflictDecision(choice: remembered, applyToAll: true)
            }
            decisions.reviewed.insert(item.destination)
            willPresentConflict?(); conflict = item
            let decision = await withCheckedContinuation { conflictContinuation = $0 }
            if decision.applyToAll { decisions.remembered = decision.choice }
            return decision
        }, cancelConflict: { [self] in
            if conflict != nil { decideConflict(ConflictDecision(choice: .cancel, applyToAll: false)) }
        }, activity: { [self] active in
            transferActivities += active ? 1 : -1
            isBusy = transferActivities > 0; browser.operationsInProgress = isBusy
        }, settled: { [self] operation, result in
            switch result {
            case let .completed(destination, replaced)?:
                // Read the new identity now, while the transfer still holds folder access.
                if let item = ActivityItem.completed(operation, destination: destination, replaced: replaced) { journal.items.append(item) }
            case .skipped?:
                journal.skipped += 1
                if let name = operation.displayName { journal.notes.append(name) }
            default: break
            }
            if consumesCut, case .completed = result, let source = operation.source { clipboard.consumed([source]) }
            await browser.refreshAfterOperations(); await didFinish?([operation])
        })
        if ids.isEmpty { isBusy = false; browser.operationsInProgress = false; return }
        didEnqueueTransfers?()
        await manager.wait(for: ids)
        let rows = manager.tasks.filter { ids.contains($0.id) }
        let failed = rows.filter { $0.status == .failed }
        let skipped = rows.filter { $0.detail == String(localized: "Skipped; destination kept") }.count
        let completed = rows.filter { $0.status == .completed }.count - skipped
        let cancelled = rows.contains { $0.status == .cancelled }
        status = String(localized: "\(completed) completed, \(skipped) skipped") + (cancelled ? String(localized: "; cancelled remaining items.") : failed.isEmpty ? "." : String(localized: "; stopped after an error."))
        let skippedRows = rows.filter { $0.detail == String(localized: "Skipped; destination kept") }.count
        recordActivity(operations, items: journal.items, skipped: max(journal.skipped, skippedRows), notes: journal.notes,
                       failure: failed.first?.detail ?? (cancelled ? String(localized: "Cancelled before all items were transferred.") : nil))
        if let failure = failed.first {
            browser.failure = BrowserFailure(title: String(localized: "Transfer failed"), reason: failure.detail, url: failure.sources.first)
        }
    }

    func transferShelf(_ entries: [FileShelfEntry], to destination: URL, move: Bool) async {
        guard canTransfer, !entries.isEmpty, let transfers,
              browser.currentURL == destination,
              evidence.source(containing: destination) == nil,
              !move || !entries.contains(where: { evidence.intersects($0.url) }) else { return }
        let sources = FilenameConflictResolver.independentSources(entries.map(\.url))
        let reviewed = entries.filter { sources.contains($0.url) }
        let service = ShelfFileOperationsService(base: service, entries: reviewed)
        await runTransfers(sources.map { move ? .move($0, to: destination) : .copy($0, to: destination) },
                           consumesCut: false, manager: transfers, using: service)
    }

    private func recordActivity(_ operations: [FileOperation], items: [ActivityItem], skipped: Int, notes: [String], failure: String?) {
        guard let activity, let activityWorkspaceID,
              let entry = ActivityEntry.batch(operations, items: items, workspaceID: activityWorkspaceID,
                                              skipped: skipped, notes: notes, failure: failure) else { return }
        activity.record(entry)
    }

    /// Reverses the checked steps of an Undo plan. Every step is checked again
    /// right before it runs; a changed item or taken name is left alone. Undo never
    /// asks to replace anything and goes through the Evidence and storage-policy checks.
    func performUndo(_ plan: ActivityUndoPlan) async -> ActivityUndoOutcome? {
        guard isAvailable, session.begin() else { return nil }
        isBusy = true; browser.operationsInProgress = true; browser.failure = nil
        status = plan.isRedo ? String(localized: "Redoing…") : String(localized: "Undoing…")
        let isProtected = evidence.protectionCheck
        var outcome = ActivityUndoOutcome()
        var performed: [FileOperation] = []
        let scopes = plan.steps.flatMap { [$0.current, $0.target ?? $0.current].map { $0.deletingLastPathComponent() } }
            .filter { $0.startAccessingSecurityScopedResource() }
        activeOperations = plan.runnable.flatMap(\.operations)
        defer {
            scopes.forEach { $0.stopAccessingSecurityScopedResource() }
            activeOperations = []; isBusy = false; browser.operationsInProgress = false; session.end()
        }
        for planned in plan.steps {
            let step = ActivityUndoPlanner.check(planned, isProtected: isProtected)
            if let reason = step.blocked { outcome.blocked.append("\(step.current.lastPathComponent): \(reason)"); continue }
            var finalURL: URL?
            do {
                for operation in step.operations {
                    try await evidenceGuard.authorize(operation, destination: nil)
                    let result = try await perform(operation, choice: nil, expected: nil)
                    performed.append(operation)
                    switch result {
                    case let .completed(destination, _): finalURL = destination
                    case .conflict(let item):
                        throw BrowserFailure(title: String(localized: "Name taken"), reason: String(localized: "“\(item.destination.lastPathComponent)” is already taken."), url: item.destination)
                    case .skipped: throw CancellationError()
                    }
                }
                if let finalURL { outcome.items.append(ActivityUndoPlanner.reversal(step, finalURL: finalURL)) }
            } catch {
                let reason = (error as? BrowserFailure)?.reason ?? error.localizedDescription
                outcome.blocked.append("\(step.current.lastPathComponent): \(reason)")
                if disconnectedFailure != nil { outcome.failure = reason; break }
            }
        }
        status = plan.isRedo
            ? String(localized: "Redo: \(outcome.items.count) of \(plan.steps.count) items.")
            : String(localized: "Undo: \(outcome.items.count) of \(plan.steps.count) items restored.")
        await browser.refreshAfterOperations()
        await didFinish?(performed)
        return outcome
    }

    func run(_ operations: [FileOperation], consumesCut: Bool = false) async {
        if let transfers, operations.allSatisfy({ $0.transferDescription != nil }) {
            await runTransfers(operations, consumesCut: consumesCut, manager: transfers, using: service)
            return
        }
        guard isAvailable, !operations.isEmpty, session.begin() else { return }
        isBusy = true
        activeOperations = operations
        disconnectedFailure = nil
        browser.operationsInProgress = true
        status = String(localized: "Working…")
        browser.failure = nil
        var completed = 0
        var skipped = 0
        var journalItems: [ActivityItem] = []
        var skippedNames: [String] = []
        var cancelled = false
        var remembered: ConflictChoice?
        var operationError: BrowserFailure?
        let scopes = operations.compactMap(\.source).filter { $0.startAccessingSecurityScopedResource() }
        defer {
            scopes.forEach { $0.stopAccessingSecurityScopedResource() }
            activeOperations = []; pendingOperation = nil
            isBusy = false
            browser.operationsInProgress = false
            session.end()
        }
        for operation in operations {
            do {
                try await evidenceGuard.authorize(operation, destination: nil)
                var result = try await perform(operation, choice: nil, expected: nil)
                var alreadyResolved = false
                while case let .conflict(item) = result {
                    // A changed destination always requires a fresh decision.
                    let decision: ConflictDecision
                    if let remembered, !alreadyResolved, remembered != .replace || item.canReplace {
                        decision = ConflictDecision(choice: remembered, applyToAll: true)
                    } else {
                        willPresentConflict?()
                        conflict = item
                        decision = await withCheckedContinuation { conflictContinuation = $0 }
                    }
                    if decision.choice == .cancel { cancelled = true; break }
                    if decision.applyToAll { remembered = decision.choice }
                    result = try await perform(operation, choice: decision.choice, expected: item.stamp)
                    alreadyResolved = true
                }
                if cancelled { break }
                switch result {
                case let .completed(destination, replaced):
                    completed += 1
                    if let item = ActivityItem.completed(operation, destination: destination, replaced: replaced) { journalItems.append(item) }
                    if consumesCut, let source = operation.source { clipboard.consumed([source]) }
                case .skipped:
                    skipped += 1
                    if let name = operation.displayName { skippedNames.append(name) }
                case .conflict: break
                }
            } catch {
                operationError = BrowserFailure(title: String(localized: "File operation failed"), reason: String(localized: "\(error.localizedDescription) Check source and destination permissions and available storage. Choose the relevant folders again if access has expired."), url: operation.source)
                break
            }
        }
        if let disconnectedFailure { operationError = disconnectedFailure; cancelled = false }
        recordActivity(operations, items: journalItems, skipped: skipped, notes: skippedNames, failure: operationError?.reason)
        status = String(localized: "\(completed) completed, \(skipped) skipped") + (cancelled ? String(localized: "; cancelled remaining items.") : operationError == nil ? "." : String(localized: "; stopped after an error."))
        // Navigation is locked for the batch. Refresh the same visible folder once.
        await browser.refreshAfterOperations()
        await didFinish?(operations)
        if let operationError { browser.failure = operationError }
    }
}

struct ActivityUndoOutcome: Sendable {
    var items: [ActivityItem] = []
    var blocked: [String] = []
    var failure: String?
}

@MainActor
private final class TransferBatchJournal {
    var items: [ActivityItem] = []
    var skipped = 0
    var notes: [String] = []
}

@MainActor
private final class TransferBatchDecisions {
    var remembered: ConflictChoice?
    var reviewed: Set<URL> = []
}
