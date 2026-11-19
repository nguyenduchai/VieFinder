import Foundation

struct StorageVolume: Identifiable, Equatable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let isInternal: Bool?
    let isLocal: Bool?
    let isRemovable: Bool?
    let isEjectable: Bool?

    var detail: String {
        if isLocal == false { return "Network volume" }
        if isInternal == true { return "Internal volume" }
        if isInternal == false { return "External volume" }
        return "Mounted volume"
    }
    var symbol: String { isLocal == false ? "network" : isInternal == true ? "internaldrive" : "externaldrive" }
}

/// Component boundaries avoid treating /Volumes/Disk 2 as part of /Volumes/Disk.
func storageContains(_ root: URL, _ url: URL) -> Bool {
    root.isFileURL && url.isFileURL && url.standardizedFileURL.pathComponents.starts(with: root.standardizedFileURL.pathComponents)
}

extension FileOperation {
    var storageURLs: [URL] {
        switch self {
        case let .copy(source, destination), let .move(source, destination): [source, destination]
        case let .rename(source, _), let .duplicate(source), let .trash(source): [source]
        case let .newFolder(directory, _): [directory]
        }
    }
}
