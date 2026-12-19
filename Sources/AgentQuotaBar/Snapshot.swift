import AppKit
import QuotaArt
import SwiftUI

/// `AgentQuotaBar --snapshot <dir>` renders the panel and menu bar icon in light and dark
/// appearance to PNG files using live data, then exits. Used to check the UI without screen capture.
@MainActor
enum Snapshot {
    static func run(dir: String, settingsOpen: Bool) {
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let store = QuotaStore()
        store.settingsOpen = settingsOpen
        Task {
            store.refresh()
            while store.status == .busy { try? await Task.sleep(for: .milliseconds(50)) }
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let ap = NSAppearance(named: appearance)!
                var measured: CGFloat = 0
                var panel = PanelView(store: store)
                panel.onHeight = { measured = $0 }
                let view = NSHostingView(rootView: panel)
                view.appearance = ap
                view.frame = NSRect(x: 0, y: 0, width: PanelController.width, height: 1400)
                view.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(300))
                view.frame.size.height = measured > 0 ? measured : 900
                view.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(1200))   // let the ring animations finish
                write(view, to: out.appendingPathComponent("panel-\(name).png"))

                // Menu bar strip: icon (+ numbers) on a light or dark bar.
                let bar = NSView(frame: NSRect(x: 0, y: 0, width: 150, height: 24))
                bar.wantsLayer = true
                bar.appearance = ap
                bar.layer?.backgroundColor = (name == "dark" ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).cgColor
                let fr = store.fractions
                let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
                    RingArt.drawTray(in: NSGraphicsContext.current!.cgContext, size: 18, fractions: fr, dark: name == "dark")
                    return true
                }
                let iv = NSImageView(frame: NSRect(x: 6, y: 3, width: 18, height: 18))
                iv.image = icon
                bar.addSubview(iv)
                let label = NSTextField(labelWithString: store.menuBarText)
                label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                label.textColor = name == "dark" ? .white : .black
                label.frame = NSRect(x: 28, y: 4, width: 120, height: 16)
                bar.addSubview(label)
                write(bar, to: out.appendingPathComponent("menubar-\(name).png"))
            }
            print("snapshot written to \(out.path)")
            exit(0)
        }
    }

    private static func write(_ view: NSView, to url: URL) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
