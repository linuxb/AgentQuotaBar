import Foundation

/// One usage window, e.g. Claude's 5-hour limit or an Antigravity model family.
struct QuotaWindow: Equatable, Sendable {
    var name: String          // "5h", "week", or a model family name
    var used: Double          // percent used, 0...100
    var resetsAt: Date?
    var minutes: Int?

    var left: Double { max(0, min(100, 100 - used)) }

    var label: String {
        switch name {
        case "5h": return "5-hour"
        case "week": return "Weekly"
        default: return name.hasPrefix("week ") ? "Weekly " + name.dropFirst(5) : name
        }
    }

    /// Builds a window; a window whose reset time has passed counts as unused.
    static func make(_ name: String, used: Double?, resetsAt: Date?, minutes: Int? = nil, now: Date) -> QuotaWindow? {
        guard var used else { return nil }
        // Past reset time: the window has rolled over, so it is unused and its next reset is unknown.
        var resetsAt = resetsAt
        if let r = resetsAt, r < now { used = 0; resetsAt = nil }
        return QuotaWindow(name: name, used: (used * 10).rounded() / 10, resetsAt: resetsAt, minutes: minutes)
    }
}

/// What one collector found for one agent.
struct AgentResult: Equatable, Sendable {
    var ok: Bool
    var windows: [QuotaWindow] = []
    var asOf: Date?
    var note: String?
    var error: String?

    static func fail(_ msg: String) -> AgentResult { AgentResult(ok: false, error: msg) }
}

enum Agent: String, CaseIterable, Identifiable, Sendable {
    case claude, codex, antigravity
    var id: String { rawValue }
    var name: String {
        switch self { case .claude: "Claude"; case .codex: "Codex"; case .antigravity: "Antigravity" }
    }
    var letter: String {
        switch self { case .claude: "C"; case .codex: "X"; case .antigravity: "A" }
    }
}

/// Which window the rings, menu bar icon and alerts follow.
enum DisplayMode: String, CaseIterable, Identifiable, Sendable {
    case tight, fiveHour = "5h", week
    var id: String { rawValue }
    var title: String {
        switch self { case .tight: "Tightest"; case .fiveHour: "5-hour"; case .week: "Weekly" }
    }

    /// Mirrors the artifact's `pick()`.
    func pick(_ r: AgentResult?) -> QuotaWindow? {
        guard let r, r.ok, !r.windows.isEmpty else { return nil }
        let ws = r.windows
        let tight = ws.min(by: { $0.left < $1.left })!
        switch self {
        case .tight: return tight
        case .fiveHour, .week:
            if let named = ws.first(where: { $0.name == rawValue }) { return named }
            // Antigravity reports per-model windows that reset about every 5 hours.
            return self == .fiveHour && !ws.contains(where: { $0.name == "week" }) ? tight : nil
        }
    }
}

enum Fmt {
    static func duration(_ s: TimeInterval) -> String {
        if s <= 0 { return "resetting" }
        let d = Int(s) / 86400, h = Int(s) % 86400 / 3600, m = Int(s) % 3600 / 60
        return d > 0 ? "\(d)d \(h)h" : h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    static func ago(_ t: Date, now: Date) -> String {
        let s = now.timeIntervalSince(t)
        if s < 90 { return "just now" }
        if s < 5400 { return "\(Int((s / 60).rounded())) min ago" }
        if s < 172_800 { return "\(Int((s / 3600).rounded())) h ago" }
        return "\(Int((s / 86400).rounded())) d ago"
    }
}
