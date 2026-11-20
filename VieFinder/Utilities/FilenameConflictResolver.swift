import Foundation

enum FilenameConflictResolver {
    static func validate(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains(":"), !name.contains("\0") else {
            throw BrowserFailure(title: String(localized: "Invalid name"), reason: String(localized: "Use a nonempty name without slash, colon, or a null character. Dot and dot-dot are reserved."), url: nil)
        }
    }

    static func copyName(for url: URL, isDirectory: Bool, isPackage: Bool, number: Int) -> String {
        let ext = (!isDirectory || isPackage) ? url.pathExtension : ""
        let stem = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        return stem + (number == 1 ? " copy" : " copy \(number)") + (ext.isEmpty ? "" : ".\(ext)")
    }

    /// Selected descendants are already included when their parent is selected.
    static func independentSources(_ urls: [URL]) -> [URL] {
        let unique = Set(urls.map(\.standardizedFileURL)).sorted { $0.path < $1.path }
        return unique.filter { candidate in
            !unique.contains { parent in
                parent != candidate && candidate.pathComponents.starts(with: parent.pathComponents)
            }
        }
    }
}
