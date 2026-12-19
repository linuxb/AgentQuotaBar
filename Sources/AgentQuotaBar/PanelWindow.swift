import AppKit
import SwiftUI

/// A borderless floating panel that behaves like a popover: it hangs under the menu bar icon and
/// closes when you click elsewhere or press Escape.
final class PanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }

    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 600),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        isMovable = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        contentView = content
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor
final class PanelController {
    static let width: CGFloat = 380
    private let panel: PanelWindow
    private let hosting: NSHostingView<PanelView>
    private var contentHeight: CGFloat = 600
    private var monitor: Any?
    private weak var anchor: NSStatusBarButton?

    var isShown: Bool { panel.isVisible }

    init(store: QuotaStore) {
        var view = PanelView(store: store)
        let box = Box()
        view.onHeight = { h in box.onHeight?(h) }
        hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        panel = PanelWindow(content: hosting)
        box.onHeight = { [weak self] h in self?.contentHeight = h; self?.layout() }
    }

    func toggle(from button: NSStatusBarButton) { isShown ? close() : show(from: button) }

    func show(from button: NSStatusBarButton) {
        anchor = button
        layout()
        panel.orderFrontRegardless()
        panel.makeKey()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    func close() {
        panel.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Places the panel under the icon, top edge fixed, height fitted to content and clamped to the screen.
    private func layout() {
        guard let button = anchor, let bw = button.window else { return }
        let iconRect = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = bw.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let top = iconRect.minY - 6
        let height = min(max(contentHeight, 200), top - visible.minY - 8)
        var x = iconRect.midX - Self.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - Self.width - 8)
        panel.setFrame(NSRect(x: x, y: top - height, width: Self.width, height: height), display: true)
    }

    private final class Box { var onHeight: ((CGFloat) -> Void)? }
}
