import Foundation
import ServiceManagement
import UserNotifications

/// App state: latest readings, settings (persisted in UserDefaults), refresh timer and low-quota alerts.
@MainActor
final class QuotaStore: ObservableObject {
    enum Status: Equatable { case idle, busy, ok, failed }

    @Published private(set) var results: [Agent: AgentResult] = [:]
    @Published private(set) var status: Status = .idle
    @Published private(set) var statusText = "Starting"
    /// Ticks every 30 s so countdowns and "x min ago" stay current.
    @Published private(set) var now = Date()

    @Published var mode: DisplayMode { didSet { defaults.set(mode.rawValue, forKey: "mode"); onChange?() } }
    @Published var everyMinutes: Int { didSet { defaults.set(everyMinutes, forKey: "every"); schedule() } }
    @Published var alertBelow: Int {
        didSet { defaults.set(alertBelow, forKey: "alert"); alerted.removeAll(); requestNotificationsIfNeeded(); checkAlerts() }
    }
    @Published var fontFamily: String { didSet { defaults.set(fontFamily, forKey: "font"); onChange?() } }
    @Published var showNumbers: Bool { didSet { defaults.set(showNumbers, forKey: "nums"); onChange?() } }
    /// Whether the Settings section in the panel is expanded (not persisted).
    @Published var settingsOpen = false
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    /// Called whenever the menu bar icon or text should be redrawn.
    var onChange: (() -> Void)?

    /// Snapshot runs use a throwaway domain so they never change the user's settings.
    private let defaults: UserDefaults
    private var timer: Timer?
    private var ticker: Timer?
    private var alerted: Set<Agent> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = DisplayMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .tight
        everyMinutes = defaults.object(forKey: "every") as? Int ?? 2
        alertBelow = defaults.object(forKey: "alert") as? Int ?? 20
        showNumbers = defaults.object(forKey: "nums") as? Bool ?? false
        fontFamily = defaults.string(forKey: "font") ?? Typeface.defaultFamily
    }

    func start() {
        schedule()
        ticker = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date(); self?.onChange?() }
        }
        requestNotificationsIfNeeded()
        refresh()
    }

    func refresh() {
        guard status != .busy else { return }
        status = .busy
        statusText = "Reading…"
        Task {
            let r = await Collectors.collectAll()
            self.results = r
            self.now = Date()
            self.status = .ok
            self.statusText = "Updated " + self.now.formatted(date: .omitted, time: .shortened)
            self.onChange?()
            self.checkAlerts()
        }
    }

    func window(for a: Agent) -> QuotaWindow? { mode.pick(results[a]) }

    /// Remaining share 0...1 per agent for the menu bar rings (nil = no data).
    var fractions: [CGFloat?] { Agent.allCases.map { window(for: $0).map { CGFloat($0.left / 100) } } }

    var menuBarText: String {
        Agent.allCases.map { a in a.letter + (window(for: a).map { "\(Int($0.left.rounded()))" } ?? "–") }
            .joined(separator: " ")
    }

    var tooltip: String {
        Agent.allCases.map { a in "\(a.name) " + (window(for: a).map { "\(Int($0.left.rounded()))%" } ?? "–") }
            .joined(separator: " · ")
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("AgentQuotaBar: login item change failed: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(max(1, everyMinutes) * 60), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: notifications

    private func requestNotificationsIfNeeded() {
        guard alertBelow > 0 else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Notifies once each time an agent's selected window drops below the threshold.
    private func checkAlerts() {
        guard alertBelow > 0 else { return }
        for a in Agent.allCases {
            guard let w = window(for: a) else { continue }
            let low = w.left < Double(alertBelow)
            if low && !alerted.contains(a) {
                alerted.insert(a)
                let content = UNMutableNotificationContent()
                content.title = "\(a.name) quota is low"
                var body = "Only \(Int(w.left.rounded()))% of the \(w.label.lowercased()) limit left"
                if let r = w.resetsAt { body += ", resets in " + Fmt.duration(r.timeIntervalSince(now)) }
                content.body = body + "."
                content.sound = .default
                UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "low-\(a.rawValue)-\(Int(now.timeIntervalSince1970))",
                                          content: content, trigger: nil))
            } else if !low {
                alerted.remove(a)
            }
        }
    }
}
