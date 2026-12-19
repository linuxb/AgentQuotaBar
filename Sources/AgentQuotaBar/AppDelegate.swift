import AppKit
import QuotaArt
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let store = QuotaStore()
    private var statusItem: NSStatusItem!
    private var panel: PanelController!
    private var appearanceObservation: NSKeyValueObservation?
    private var appAppearanceObservation: NSKeyValueObservation?
    private var lastDark: Bool?

    func applicationDidFinishLaunching(_ note: Notification) {
        UNUserNotificationCenter.current().delegate = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = statusItem.button!
        button.target = self
        button.action = #selector(statusClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeft
        // The menu bar can be light or dark independently of the app; redraw whenever it flips.
        appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.updateStatusItem() }
        }
        appAppearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.updateAppIcon(); self?.updateStatusItem() }
        }

        panel = PanelController(store: store)
        store.onChange = { [weak self] in self?.updateStatusItem() }
        updateAppIcon()
        updateStatusItem()
        store.start()
    }

    // MARK: status item

    private func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let dark = isDark(button.effectiveAppearance)
        if lastDark != dark {
            NSLog("AgentQuotaBar: menu bar icon drawn for %@ appearance", dark ? "dark" : "light")
            lastDark = dark
        }
        let fr = store.fractions
        let size: CGFloat = 18
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            if let ctx = NSGraphicsContext.current?.cgContext {
                RingArt.drawTray(in: ctx, size: size, fractions: fr, dark: dark)
            }
            return true
        }
        img.isTemplate = false
        button.image = img
        if store.showNumbers {
            button.attributedTitle = NSAttributedString(string: " " + store.menuBarText, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            ])
        } else {
            button.title = ""
        }
        button.toolTip = store.tooltip
        button.setAccessibilityLabel("Agent quota: " + store.tooltip)
    }

    private func updateAppIcon() {
        NSApp.applicationIconImage = RingArt.appIconImage(pixels: 512, dark: isDark(NSApp.effectiveAppearance))
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let ev = NSApp.currentEvent
        if ev?.type == .rightMouseUp || ev?.modifierFlags.contains(.control) == true {
            panel.close()
            showMenu()
        } else {
            togglePanel()
        }
    }

    private func togglePanel() {
        guard let button = statusItem.button else { return }
        if !panel.isShown { store.refresh() }
        panel.toggle(from: button)
    }

    // MARK: right-click menu

    private func showMenu() {
        let menu = NSMenu()
        for a in Agent.allCases {
            let text: String
            if let w = store.window(for: a) {
                text = "\(a.name) — \(Int(w.left.rounded()))% left (\(w.label))"
            } else {
                text = "\(a.name) — " + (store.results[a]?.ok == false ? "no data" : "–")
            }
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(item("Refresh now", #selector(refreshNow), "r"))
        menu.addItem(item("Show panel", #selector(showPanel), ""))
        let sub = NSMenu()
        for m in DisplayMode.allCases {
            let mi = item(m.title, #selector(pickMode(_:)), "")
            mi.representedObject = m.rawValue
            mi.state = store.mode == m ? .on : .off
            sub.addItem(mi)
        }
        let modes = NSMenuItem(title: "Menu bar shows", action: nil, keyEquivalent: "")
        modes.submenu = sub
        menu.addItem(modes)
        menu.addItem(.separator())
        menu.addItem(item("Quit Agent Quota", #selector(quit), "q"))

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func refreshNow() { store.refresh() }
    @objc private func showPanel() {
        guard let button = statusItem.button else { return }
        // Let the menu finish closing first.
        DispatchQueue.main.async { [self] in
            if !panel.isShown { store.refresh(); panel.show(from: button) }
        }
    }
    @objc private func pickMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let m = DisplayMode(rawValue: raw) { store.mode = m }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    // Show banners even though this app counts as active while the panel is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
