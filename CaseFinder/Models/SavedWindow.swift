import Foundation

/// A Workspace has at most one live window. Closed Workspaces keep their pane state.
struct SavedWindow: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var workspaceID: UUID
    var frame: WindowFrame?
    var sidebarVisible = true

    private enum CodingKeys: String, CodingKey { case id, workspaceID, frame, sidebarVisible }
    init(id: UUID = UUID(), workspaceID: UUID, frame: WindowFrame? = nil, sidebarVisible: Bool = true) {
        self.id = id; self.workspaceID = workspaceID; self.frame = frame; self.sidebarVisible = sidebarVisible
    }
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        workspaceID = try values.decode(UUID.self, forKey: .workspaceID)
        frame = try values.decodeIfPresent(WindowFrame.self, forKey: .frame)
        sidebarVisible = try values.decodeIfPresent(Bool.self, forKey: .sidebarVisible) ?? true
    }
}

struct WindowFrame: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(_ frame: CGRect) {
        x = frame.origin.x; y = frame.origin.y; width = frame.width; height = frame.height
    }

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var isValid: Bool {
        [x, y, width, height].allSatisfy { $0.isFinite && abs($0) <= 100_000 } && width > 0 && height > 0
    }

    /// Changed display arrangements must not leave a restored title bar offscreen.
    func constrained(to screens: [CGRect], minimum: CGSize) -> CGRect? {
        guard isValid, let screen = screens.max(by: { rect.intersection($0).area < rect.intersection($1).area }) else { return nil }
        let size = CGSize(width: max(minimum.width, min(width, screen.width)),
                          height: max(minimum.height, min(height, screen.height)))
        return CGRect(x: max(screen.minX, min(x, screen.maxX - size.width)),
                      y: max(screen.minY, min(y, screen.maxY - size.height)), width: size.width, height: size.height)
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
