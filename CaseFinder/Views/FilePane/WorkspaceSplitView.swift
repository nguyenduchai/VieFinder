import AppKit
import SwiftUI

/// A narrowly scoped public AppKit bridge: SwiftUI split views do not expose
/// divider positions. The Workspace owns proportions, NSSplitView owns dragging.
struct WorkspaceSplitView<First: View, Second: View>: NSViewRepresentable {
    let vertical: Bool
    @Binding var fraction: Double
    @ViewBuilder let first: () -> First
    @ViewBuilder let second: () -> Second

    func makeNSView(context: Context) -> SavedSplitView<First, Second> {
        let split = SavedSplitView(first: first(), second: second())
        split.isVertical = vertical
        split.dividerStyle = .thin
        split.desiredFraction = fraction
        split.changed = { fraction = $0 }
        return split
    }

    func updateNSView(_ split: SavedSplitView<First, Second>, context: Context) {
        split.first.rootView = first()
        split.second.rootView = second()
        split.changed = { fraction = $0 }
        if abs(split.desiredFraction - fraction) > 0.0001 {
            split.desiredFraction = fraction
            split.needsLayout = true
        }
    }
}

@MainActor
final class SavedSplitView<First: View, Second: View>: NSSplitView {
    let first: NSHostingView<First>
    let second: NSHostingView<Second>
    var desiredFraction = 0.5
    var changed: ((Double) -> Void)?
    private var applying = false
    private var lastSize = NSSize.zero
    private let positionDelegate = WorkspaceSplitDelegate()
    override var isFlipped: Bool { true }

    init(first: First, second: Second) {
        self.first = NSHostingView(rootView: first)
        self.second = NSHostingView(rootView: second)
        super.init(frame: .zero)
        self.first.sizingOptions = []
        self.second.sizingOptions = []
        addSubview(self.first)
        addSubview(self.second)
        positionDelegate.minimum = { [weak self] in self?.minimum ?? 0 }
        positionDelegate.maximum = { [weak self] in guard let self else { return 0 }; return length - minimum }
        positionDelegate.resize = { [weak self] in self?.applyProportion() }
        positionDelegate.didResize = { [weak self] in self?.captureProportion() }
        delegate = positionDelegate
    }

    required init?(coder: NSCoder) { return nil }

    override func layout() {
        super.layout()
        applyProportion()
    }

    private var length: CGFloat { (isVertical ? bounds.width : bounds.height) - dividerThickness }
    private var minimum: CGFloat { min(isVertical ? 280 : 200, max(0, length / 2)) }

    private func applyProportion() {
        guard subviews.count == 2, length > 0, bounds.width > 0, bounds.height > 0, !applying else { return }
        applying = true
        defer { applying = false }
        lastSize = bounds.size
        let position = max(minimum, min(length - minimum, length * desiredFraction))
        // Keep the cross axis finite before NSSplitView positions its divider.
        if isVertical {
            first.frame = NSRect(x: 0, y: 0, width: position, height: bounds.height)
            second.frame = NSRect(x: position + dividerThickness, y: 0, width: length - position, height: bounds.height)
        } else {
            first.frame = NSRect(x: 0, y: 0, width: bounds.width, height: position)
            second.frame = NSRect(x: 0, y: position + dividerThickness, width: bounds.width, height: length - position)
        }
    }

    private func captureProportion() {
        guard !applying, bounds.size == lastSize, length > 0 else { return }
        let value = Double((isVertical ? first.frame.width : first.frame.height) / length)
        guard value > 0, value < 1, abs(value - desiredFraction) > 0.0001 else { return }
        desiredFraction = value
        // Native callbacks can occur during a SwiftUI update; publish afterward.
        Task { @MainActor [weak self] in
            guard let self, abs(desiredFraction - value) < 0.0001 else { return }
            changed?(value)
        }
    }
}

/// NSSplitView forwards some responder queries to its delegate. A separate
/// object is essential: making the split view its own delegate causes recursion.
@MainActor
private final class WorkspaceSplitDelegate: NSObject, NSSplitViewDelegate {
    var minimum: (() -> CGFloat)?
    var maximum: (() -> CGFloat)?
    var resize: (() -> Void)?
    var didResize: (() -> Void)?
    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) { resize?() }
    func splitViewDidResizeSubviews(_ notification: Notification) { didResize?() }
    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat { minimum?() ?? proposedMinimumPosition }
    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat { maximum?() ?? proposedMaximumPosition }
    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool { false }
}
