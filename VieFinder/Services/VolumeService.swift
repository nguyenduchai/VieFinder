import AppKit
import Observation

protocol VolumeProviding: Sendable {
    func mountedVolumes() async throws -> [StorageVolume]
}

actor MountedVolumeService: VolumeProviding {
    func mountedVolumes() async throws -> [StorageVolume] {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeIsInternalKey, .volumeIsLocalKey,
                                        .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeTotalCapacityKey,
                                        .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) else {
            throw BrowserFailure(title: String(localized: "Storage unavailable"), reason: String(localized: "macOS could not list mounted volumes. Try refreshing Storage."), url: nil)
        }
        return try urls.map { url in
            try Task.checkCancellation()
            let values = try? url.resourceValues(forKeys: keys)
            let available = values?.volumeAvailableCapacityForImportantUsage ?? values?.volumeAvailableCapacity.map(Int64.init)
            return StorageVolume(url: url.standardizedFileURL, name: values?.volumeLocalizedName ?? (url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent),
                                 isInternal: values?.volumeIsInternal, isLocal: values?.volumeIsLocal,
                                 isRemovable: values?.volumeIsRemovable, isEjectable: values?.volumeIsEjectable,
                                 totalCapacity: values?.volumeTotalCapacity.map(Int64.init), availableCapacity: available)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// App-wide mount information is discovery, never a sandbox authorization grant.
@MainActor
@Observable
final class VolumeService {
    private let provider: any VolumeProviding
    private var observation: VolumeObservation?
    private var revision = 0
    private(set) var volumes: [StorageVolume] = []
    private(set) var failure: String?
    private(set) var isRefreshing = false
    private(set) var unavailableRoots: Set<URL> = []
    var didUnmount: (@MainActor (URL) -> Void)?

    init(provider: any VolumeProviding = MountedVolumeService()) { self.provider = provider }

    func start(center suppliedCenter: NotificationCenter? = nil) async {
        guard observation == nil else { return }
        let center = suppliedCenter ?? NSWorkspace.shared.notificationCenter
        observation = VolumeObservation(center: center) { [weak self] name, url in
            self?.receive(name, url: url)
        }
        await refresh()
    }

    func refresh() async {
        revision += 1
        let request = revision
        isRefreshing = true
        defer { if revision == request { isRefreshing = false } }
        do {
            let loaded = try await provider.mountedVolumes()
            guard request == revision else { return }
            volumes = loaded
            // Only an explicit mounted snapshot clears the unavailable marker.
            unavailableRoots = unavailableRoots.filter { root in !loaded.contains { $0.url.standardizedFileURL.path == root.path } }
            failure = nil
        } catch {
            if request == revision { failure = error.localizedDescription }
        }
    }

    /// Asks macOS to unmount and eject a removable volume. Failures are reported, never retried silently.
    func eject(_ volume: StorageVolume) async {
        let url = volume.url
        let result: String? = await Task.detached {
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: url); return nil }
            catch { return error.localizedDescription }
        }.value
        if let result { failure = result } else { await refresh() }
    }

    func unavailableVolume(containing url: URL) -> URL? { unavailableRoots.first { storageContains($0, url) } }

    func receive(_ name: Notification.Name, url: URL?) {
        if name == NSWorkspace.didUnmountNotification, let url, url.isFileURL {
            let root = URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true)
            revision += 1 // Reject an in-flight pre-unmount snapshot.
            volumes.removeAll { $0.url.standardizedFileURL.path == root.path }
            unavailableRoots.insert(root)
            didUnmount?(root)
        }
        Task { [weak self] in await self?.refresh() }
    }
}

/// Immutable token owner balances NotificationCenter registration on release.
private final class VolumeObservation: @unchecked Sendable {
    private let center: NotificationCenter
    private let tokens: [NSObjectProtocol]
    @MainActor init(center: NotificationCenter, action: @escaping @MainActor @Sendable (Notification.Name, URL?) -> Void) {
        self.center = center
        tokens = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { notification in
                let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
                Task { @MainActor in action(name, url) }
            }
        }
    }
    deinit { tokens.forEach(center.removeObserver) }
}
