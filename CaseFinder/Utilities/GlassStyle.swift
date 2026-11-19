import SwiftUI

/// Liquid Glass on macOS 26 and later, with the pre-26 appearance as fallback.
/// Glass is reserved for floating navigation controls; file content stays opaque.
extension View {
    /// Applies the system glass material in `shape`. Before macOS 26 the view
    /// keeps its previous look: a quiet fill when `fallbackFill` is true, otherwise nothing.
    @ViewBuilder func caseGlass<S: Shape>(in shape: S, fallbackFill: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else if fallbackFill {
            background(.quaternary.opacity(0.5), in: shape)
        } else {
            self
        }
    }

    /// Groups nearby glass shapes so the system can blend and morph them together.
    @ViewBuilder func caseGlassContainer(spacing: CGFloat? = nil) -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }
}

enum CaseGlass {
    static var isAvailable: Bool {
        if #available(macOS 26.0, *) { true } else { false }
    }
}
