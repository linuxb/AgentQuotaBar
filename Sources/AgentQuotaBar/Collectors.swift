import Foundation

/// Reads quota data that the three agents leave on this Mac. Nothing leaves the machine and no
/// login credentials are read: Claude and Codex are plain local files, Antigravity is asked over 127.0.0.1.
enum Collectors {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static func collectAll() async -> [Agent: AgentResult] {
        let now = Date()
        async let ag = antigravity(now: now)
        async let live = codexLive(now: now)
        let c = claude(now: now)
        let x = await live ?? codex(now: now)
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

    // MARK: Codex (live) — ask the codex CLI's app server, the same source the Codex app uses

    /// Where the codex CLI can live: bundled in ChatGPT.app / Codex.app, or installed on the PATH.
    static func codexBinary() -> String? {
        let fm = FileManager.default
        let bundled = ["Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                       "Applications/Codex.app/Contents/Resources/codex"]
        var candidates = bundled.map { "/" + $0 } + bundled.map { home.appendingPathComponent($0).path }
        candidates += ["/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                       home.appendingPathComponent(".local/bin/codex").path]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Runs `codex app-server` and calls `account/rateLimits/read`. The codex CLI signs in by itself;
    /// this app never reads its credentials. Returns nil if codex is missing or does not answer.
    static func codexLive(now: Date) async -> AgentResult? {
        guard let bin = codexBinary() else { return nil }
        return await Task.detached { () -> AgentResult? in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: bin)
            proc.arguments = ["app-server"]
            let input = Pipe(), output = Pipe()
            proc.standardInput = input
            proc.standardOutput = output
            proc.standardError = FileHandle.nullDevice
            do { try proc.run() } catch { return nil }
            // Give up after 15 s: terminating the process closes its output and ends the read loop.
            let watchdog = DispatchWorkItem { if proc.isRunning { proc.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: watchdog)
            defer {
                watchdog.cancel()
                if proc.isRunning { proc.terminate() }
            }
            let requests: [[String: Any]] = [
                ["id": 1, "method": "initialize",
                 "params": ["clientInfo": ["name": "agentquotabar", "version": "1.0"]]],
                ["method": "initialized"],
                ["id": 2, "method": "account/rateLimits/read"],
            ]
            for r in requests {
                guard var line = try? JSONSerialization.data(withJSONObject: r) else { return nil }
                line.append(0x0A)
                try? input.fileHandleForWriting.write(contentsOf: line)
            }
            var buffer = Data()
            while true {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { return nil }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[buffer.startIndex..<nl]
                    buffer.removeSubrange(buffer.startIndex...nl)
                    guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          num(obj["id"]) == 2 else { continue }
                    return codexResult(obj["result"] as? [String: Any], now: now)
                }
            }
        }.value
    }

    static func codexResult(_ result: [String: Any]?, now: Date) -> AgentResult? {
        guard let rl = result?["rateLimits"] as? [String: Any] else { return nil }
        let p = rl["primary"] as? [String: Any] ?? [:]
        let s = rl["secondary"] as? [String: Any] ?? [:]
        let ws = [
            QuotaWindow.make("5h", used: num(p["usedPercent"]), resetsAt: date(p["resetsAt"]),
                             minutes: num(p["windowDurationMins"]).map(Int.init), now: now),
            QuotaWindow.make("week", used: num(s["usedPercent"]), resetsAt: date(s["resetsAt"]),
                             minutes: num(s["windowDurationMins"]).map(Int.init), now: now),
        ].compactMap { $0 }
        guard !ws.isEmpty else { return nil }
        var parts: [String] = []
        if let plan = rl["planType"] as? String, !plan.isEmpty { parts.append("Plan: " + plan.capitalized) }
        if let credits = rl["individualLimit"] as? [String: Any], credits["unit"] as? String == "credit",
           let limit = num(credits["limit"]) {
            let left = max(0, limit - (num(credits["used"]) ?? 0))
            parts.append("Monthly credits: " + String(format: left == left.rounded() ? "%.0f" : "%.1f", left) + " left")
        }
        return AgentResult(ok: true, windows: ws, asOf: now,
                           note: parts.isEmpty ? "Live from your Codex account" : parts.joined(separator: " · "))
    }

    // MARK: Codex (fallback) — newest rate_limits event in local session logs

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
                                   note: "From your latest local Codex session (codex CLI not found, so this may be out of date)")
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
        var servers: [(base: String, csrf: String)] = []
        for f in files {
            guard let d = try? Data(contentsOf: f),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let csrf = o["csrfToken"] as? String, !csrf.isEmpty,
                  let pid = num(o["pid"]), kill(pid_t(pid), 0) == 0 else { continue }
            if let port = num(o["httpsPort"]) { servers.append(("https://127.0.0.1:\(Int(port))", csrf)) }
            if let port = num(o["httpPort"]) { servers.append(("http://127.0.0.1:\(Int(port))", csrf)) }
        }
        guard !servers.isEmpty else { return .fail("Antigravity is not running (open it to see its quota)") }

        let session = URLSession(configuration: .ephemeral, delegate: LocalhostTrust(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        /// POSTs a read-only LanguageServerService call to the first server that answers.
        func call(_ method: String) async -> [String: Any]? {
            let body = try! JSONSerialization.data(withJSONObject:
                ["metadata": ["ideName": "antigravity", "extensionName": "antigravity", "locale": "en"]])
            for (base, csrf) in servers {
                guard let url = URL(string: base + "/exa.language_server_pb.LanguageServerService/" + method) else { continue }
                var req = URLRequest(url: url, timeoutInterval: 4)
                req.httpMethod = "POST"
                req.httpBody = body
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
                req.setValue(csrf, forHTTPHeaderField: "X-Codeium-Csrf-Token")
                if let (data, resp) = try? await session.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    return obj
                }
            }
            return nil
        }

        let summary = await call("RetrieveUserQuotaSummary")
        let status = await call("GetUserStatus")?["userStatus"] as? [String: Any] ?? [:]
        let plan = ((status["planStatus"] as? [String: Any])?["planInfo"] as? [String: Any])?["planName"] as? String
        let note = plan.map { "Plan: " + $0 }

        // Preferred: the quota summary, where Gemini models share one 5-hour and one weekly bucket.
        let groups = (summary?["response"] as? [String: Any])?["groups"] as? [[String: Any]] ?? []
        if let gemini = groups.first(where: { ($0["displayName"] as? String ?? "").localizedCaseInsensitiveContains("gemini") }) {
            var ws: [QuotaWindow] = []
            for b in gemini["buckets"] as? [[String: Any]] ?? [] {
                let window = (b["window"] as? String ?? "").lowercased()
                let (name, minutes): (String, Int)
                switch window {
                case "5h": (name, minutes) = ("5h", 300)
                case "weekly", "week": (name, minutes) = ("week", 10080)
                default: continue
                }
                let used = num(b["remainingFraction"]).map { (1 - $0) * 100 } ?? 100
                if let w = QuotaWindow.make(name, used: used, resetsAt: iso(b["resetTime"] as? String),
                                            minutes: minutes, now: now) {
                    ws.append(w)
                }
            }
            if !ws.isEmpty {
                ws.sort { $0.name == "5h" && $1.name != "5h" }
                return AgentResult(ok: true, windows: ws, asOf: now, note: note)
            }
        }

        // Fallback for builds without the summary: per-model quota (the 5-hour limit only).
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
        if !models.isEmpty { return AgentResult(ok: true, windows: models, asOf: now, note: note) }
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
