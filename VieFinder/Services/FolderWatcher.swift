import CoreServices
import Foundation

/// Reports changes to the direct contents of one folder: items added, removed,
/// renamed or modified, including iCloud download and upload state changes that
/// macOS records on the items. Uses FSEvents, never polls and never reads contents.
@MainActor
final class FolderWatcher {
    private nonisolated(unsafe) var stream: FSEventStreamRef?
    private let folder: String
    private let changed: @MainActor () -> Void

    init?(_ url: URL, changed: @escaping @MainActor () -> Void) {
        folder = url.standardizedFileURL.resolvingSymlinksInPath().path
        self.changed = changed
        var context = FSEventStreamContext(version: 0, info: nil, retain: nil, release: nil, copyDescription: nil)
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            MainActor.assumeIsolated { watcher.received(Array(list.prefix(count))) }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes)
        guard let stream = FSEventStreamCreate(nil, callback, &context, [folder] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else { stop(); return nil }
    }

    /// FSEvents is recursive; only the folder itself and its direct children matter here.
    private func received(_ paths: [String]) {
        let relevant = paths.contains { path in
            let value = (path as NSString).standardizingPath
            return value == folder || (value as NSString).deletingLastPathComponent == folder
        }
        if relevant { changed() }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
}
