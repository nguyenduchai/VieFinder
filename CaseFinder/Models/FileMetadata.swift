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
        MetadataSection(title: "General", fields: [
            MetadataField(name: "Filename", value: item.name),
            MetadataField(name: "Extension", value: item.fileExtension ?? "—"),
            MetadataField(name: "Path", value: item.url.path),
            MetadataField(name: "Size", value: item.formattedSize),
            MetadataField(name: "Created", value: item.creationDate?.formatted(date: .abbreviated, time: .standard) ?? "Unavailable"),
            MetadataField(name: "Modified", value: item.modificationDate?.formatted(date: .abbreviated, time: .standard) ?? "Unavailable")
        ])
    }
}
