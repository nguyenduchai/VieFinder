import Foundation

struct MetadataField: Identifiable, Equatable, Sendable {
    var id: String { name }
    let name: String
    let value: String
}

struct MetadataSection: Identifiable, Equatable, Sendable {
    var id: String { title }
    let title: String
    var fields: [MetadataField]
}

struct FileMetadata: Equatable, Sendable {
    var sections: [MetadataSection]
    var notice: String?

    static func general(_ item: FileItem) -> MetadataSection {
        MetadataSection(title: String(localized: "General"), fields: [
            MetadataField(name: String(localized: "Filename"), value: item.name),
            MetadataField(name: String(localized: "Extension"), value: item.fileExtension ?? "—"),
            MetadataField(name: String(localized: "Path"), value: item.url.path),
            MetadataField(name: String(localized: "Size"), value: item.formattedSize),
            MetadataField(name: String(localized: "Created"), value: item.creationDate?.formatted(date: .abbreviated, time: .standard) ?? String(localized: "Unavailable")),
            MetadataField(name: String(localized: "Modified"), value: item.modificationDate?.formatted(date: .abbreviated, time: .standard) ?? String(localized: "Unavailable"))
        ])
    }
}
