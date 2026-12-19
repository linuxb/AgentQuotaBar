import Foundation

/// Reads quota data that the three agents leave on this Mac. Nothing leaves the machine and no
/// login credentials are read: Claude and Codex are plain local files, Antigravity is asked over 127.0.0.1.
enum Collectors {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static func collectAll() async -> [Agent: AgentResult] {
        let now = Date()
        async let ag = antigravity(now: now)
        let c = claude(now: now)
        let x = codex(now: now)
        return [.claude: c, .codex: x, .antigravity: await ag]
    }

    // MARK: Claude — samples the Claude desktop app records every ~15 min

    static func claude(now: Date) -> AgentResult {
        let url = home.appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let samples = obj["samples"] as? [[String: Any]], !samples.isEmpty else {
            return .fail("No usage history from the Claude desktop app yet (open Claude to record it)")
        }
        let latest = samples.max { num($0["t"]) ?? 0 < num($1["t"]) ?? 0 }!
        let t = Date(timeIntervalSince1970: (num(latest["t"]) ?? 0) / 1000)
        let u = latest["u"] as? [String: Any] ?? [:]
        var ws: [QuotaWindow] = []
        if let fh = num(u["fh"]) {
            // The 5-hour window has certainly rolled over if the newest sample is older than 5 hours.
            let stale = now.timeIntervalSince(t) > 5 * 3600
            ws.append(QuotaWindow(name: "5h", used: stale ? 0 : fh, resetsAt: nil, minutes: 300))
        }
        if let sd = num(u["sd"]) {
            ws.append(QuotaWindow(name: "week", used: sd, resetsAt: nil, minutes: 10080))
        }
        guard !ws.isEmpty else { return .fail("Claude usage history has no numbers") }
        return AgentResult(ok: true, windows: ws, asOf: t,
                           note: "Recorded by the Claude desktop app every ~15 min while it runs")
    }

    // MARK: Codex — newest rate_limits event in local session logs

    static func codex(now: Date) -> AgentResult {
        let root = home.appendingPathComponent(".codex/sessions")
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                         options: [.skipsHiddenFiles]) else {
            return .fail("No Codex session logs found")
        }
        var files: [(URL, Date)] = []
        for case let url as URL in walker where url.pathExtension == "jsonl" {
            let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            files.append((url, m))
        }
        guard !files.isEmpty else { return .fail("No Codex session logs found") }
        files.sort { $0.1 > $1.1 }

        for (url, mtime) in files.prefix(8) {
            guard let fh = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? fh.close() }
            let size = (try? fh.seekToEnd()) ?? 0
            try? fh.seek(toOffset: size > 4_000_000 ? size - 4_000_000 : 0)
            guard let data = try? fh.readToEnd() else { continue }
            let text = String(decoding: data, as: UTF8.self)
            for line in text.split(separator: "\n", omittingEmptySubsequences: true).reversed() {
                guard line.contains("\"rate_limits\""),
                      let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let payload = obj["payload"] as? [String: Any],
                      let rl = payload["rate_limits"] as? [String: Any] else { continue }
                let p = rl["primary"] as? [String: Any] ?? [:]
                let s = rl["secondary"] as? [String: Any] ?? [:]
                if p.isEmpty && s.isEmpty { continue }
                let ws = [
                    QuotaWindow.make("5h", used: num(p["used_percent"]), resetsAt: date(p["resets_at"]),
                                     minutes: num(p["window_minutes"]).map(Int.init), now: now),
                    QuotaWindow.make("week", used: num(s["used_percent"]), resetsAt: date(s["resets_at"]),
                                     minutes: num(s["window_minutes"]).map(Int.init), now: now),
                ].compactMap { $0 }
                return AgentResult(ok: true, windows: ws, asOf: iso(obj["timestamp"] as? String) ?? mtime,
                                   note: "From your latest Codex session; refreshes when you use Codex")
            }
        }
        return .fail("No rate-limit data in recent Codex sessions")
    }

    // MARK: Antigravity — ask its local language server (only while the app runs)

    static func antigravity(now: Date) async -> AgentResult {
        let dir = home.appendingPathComponent(".gemini/antigravity/daemon")
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]))
                     ?? []).filter { $0.pathExtension == "json" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                return a > b
            }
        var targets: [(URL, String)] = []
        for f in files {
            guard let d = try? Data(contentsOf: f),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let csrf = o["csrfToken"] as? String, !csrf.isEmpty,
                  let pid = num(o["pid"]), kill(pid_t(pid), 0) == 0 else { continue }
            let path = "/exa.language_server_pb.LanguageServerService/GetUserStatus"
            if let port = num(o["httpsPort"]), let u = URL(string: "https://127.0.0.1:\(Int(port))\(path)") {
                targets.append((u, csrf))
            }
            if let port = num(o["httpPort"]), let u = URL(string: "http://127.0.0.1:\(Int(port))\(path)") {
                targets.append((u, csrf))
            }
        }
        guard !targets.isEmpty else { return .fail("Antigravity is not running (open it to see its quota)") }

        let body = try! JSONSerialization.data(withJSONObject:
            ["metadata": ["ideName": "antigravity", "extensionName": "antigravity", "locale": "en"]])
        let session = URLSession(configuration: .ephemeral, delegate: LocalhostTrust(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        for (url, csrf) in targets {
            var req = URLRequest(url: url, timeoutInterval: 4)
            req.httpMethod = "POST"
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
            req.setValue(csrf, forHTTPHeaderField: "X-Codeium-Csrf-Token")
            guard let (data, resp) = try? await session.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let status = obj["userStatus"] as? [String: Any] ?? [:]
            let cfgs = ((status["cascadeModelConfigData"] as? [String: Any])?["clientModelConfigs"] as? [[String: Any]]) ?? []
            var fams: [String: QuotaWindow] = [:]
            for c in cfgs {
                guard let q = c["quotaInfo"] as? [String: Any] else { continue }
                let used = num(q["remainingFraction"]).map { (1 - $0) * 100 } ?? 100
                let fam = familyName(c["label"] as? String ?? "model")
                // Only Gemini models are shown; other models in Antigravity (Claude, GPT, …) are skipped.
                guard fam.localizedCaseInsensitiveContains("gemini") else { continue }
                if let w = QuotaWindow.make(fam, used: used, resetsAt: iso(q["resetTime"] as? String), now: now),
                   fams[fam].map({ w.used > $0.used }) ?? true {
                    fams[fam] = w
                }
            }
            let models = fams.values.sorted { $0.used != $1.used ? $0.used > $1.used : $0.name < $1.name }
            if !models.isEmpty {
                let plan = ((status["planStatus"] as? [String: Any])?["planInfo"] as? [String: Any])?["planName"] as? String
                return AgentResult(ok: true, windows: models, asOf: now, note: plan.map { "Plan: " + $0 })
            }
        }
        return .fail("Antigravity is running but did not report Gemini quota")
    }

    /// "Gemini 3 Pro (High)" → "Gemini 3 Pro"
    static func familyName(_ label: String) -> String {
        label.replacingOccurrences(of: #"\s*\(.*\)\s*$"#, with: "", options: .regularExpression)
    }

    // MARK: helpers

    static func num(_ v: Any?) -> Double? {
        switch v {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }

    static func date(_ v: Any?) -> Date? { num(v).map { Date(timeIntervalSince1970: $0) } }

    static func iso(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

/// Antigravity's local server uses a self-signed certificate. Trust it for 127.0.0.1 only.
final class LocalhostTrust: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == "127.0.0.1", let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
