import AppKit

let app = NSApplication.shared
let args = CommandLine.arguments
Plex.register()
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    MainActor.assumeIsolated { Snapshot.run(dir: args[i + 1], settingsOpen: args.contains("--settings")) }
    app.setActivationPolicy(.prohibited)
    app.run()
} else {
    let delegate = MainActor.assumeIsolated { AppDelegate() }
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon (LSUIElement is set too)
    app.run()
}
