import AppKit
import UniformTypeIdentifiers

/// The icons macOS itself shows for files and folders (document types, app icons,
/// custom folder icons), cached per item. Never reads file contents.
@MainActor
enum FileIcons {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>(); cache.countLimit = 2000; return cache
    }()

    static func icon(for item: FileItem, protected: Bool = false) -> NSImage {
        let stamp = item.modificationDate?.timeIntervalSinceReferenceDate ?? 0
        let key = "\(item.url.path)|\(stamp)|\(protected)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let base: NSImage
        if item.metadataUnavailable { base = NSWorkspace.shared.icon(for: .data) }
        else { base = NSWorkspace.shared.icon(forFile: item.url.path) }
        let image = protected ? badged(base) : base
        cache.setObject(image, forKey: key)
        return image
    }

    /// Evidence Sources keep their real icon with a small orange lock badge.
    private static func badged(_ base: NSImage) -> NSImage {
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            base.draw(in: rect)
            let badge = NSRect(x: rect.maxX - 30, y: rect.minY + 1, width: 29, height: 29)
            NSColor.systemOrange.setFill(); NSBezierPath(ovalIn: badge).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .bold).applying(.init(paletteColors: [.white]))
            NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config)?
                .draw(in: badge.insetBy(dx: 7.5, dy: 6.5))
            return true
        }
        image.accessibilityDescription = String(localized: "EVIDENCE — READ ONLY")
        return image
    }

    /// The iCloud status badge in the label colour that matches its urgency.
    static func cloudBadge(_ state: CloudFileState, pointSize: CGFloat = 13) -> NSImage? {
        let color: NSColor
        switch state.emphasis {
        case .quiet: color = .tertiaryLabelColor
        case .normal: color = .secondaryLabelColor
        case .active: color = .controlAccentColor
        case .attention: color = .systemOrange
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular).applying(.init(paletteColors: [color]))
        return NSImage(systemSymbolName: state.symbolName, accessibilityDescription: state.title)?.withSymbolConfiguration(config)
    }
}
