import json, os, re, subprocess, time, glob, ssl, urllib.request

NOW = time.time()
HOME = os.path.expanduser("~")


def win(name, used, resets_at, minutes=None):
    if used is None:
        return None
    if resets_at and resets_at < NOW:
        used = 0.0
    return {"name": name, "used": round(float(used), 1), "resets_at": resets_at, "minutes": minutes}


def iso_to_ts(s):
    if not s:
        return None
    try:
        from datetime import datetime
        return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()
    except Exception:
        return None


# ---------- Codex: newest rate_limits event in local session logs ----------
def codex():
    files = glob.glob(os.path.join(HOME, ".codex/sessions/**/*.jsonl"), recursive=True)
    if not files:
        return {"ok": False, "error": "No Codex session logs found"}
    files.sort(key=os.path.getmtime, reverse=True)
    for f in files[:8]:
        try:
            with open(f, "rb") as fh:
                fh.seek(0, 2)
                size = fh.tell()
                fh.seek(max(0, size - 4_000_000))
                lines = fh.read().decode("utf-8", "ignore").splitlines()
        except Exception:
            continue
        for line in reversed(lines):
            if '"rate_limits"' not in line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            rl = (obj.get("payload") or {}).get("rate_limits") or {}
            p, s = rl.get("primary") or {}, rl.get("secondary") or {}
            if not p and not s:
                continue
            ws = [
                win("5h", p.get("used_percent"), p.get("resets_at"), p.get("window_minutes")),
                win("week", s.get("used_percent"), s.get("resets_at"), s.get("window_minutes")),
            ]
            return {"ok": True, "windows": [w for w in ws if w],
                    "as_of": iso_to_ts(obj.get("timestamp")) or os.path.getmtime(f),
                    "note": "From your latest Codex session; refreshes when you use Codex"}
    return {"ok": False, "error": "No rate-limit data in recent Codex sessions"}


# ---------- Claude: samples the Claude desktop app records every ~15 min ----------
def claude():
    p = os.path.join(HOME, "Library/Application Support/Claude/plan-usage-history.json")
    try:
        samples = json.load(open(p)).get("samples") or []
    except Exception:
        samples = []
    if samples:
        s = max(samples, key=lambda x: x.get("t", 0))
        t = s.get("t", 0) / 1000
        u = s.get("u") or {}
        fh = u.get("fh")
        stale5h = NOW - t > 5 * 3600
        ws = [
            {"name": "5h", "used": 0.0 if stale5h else fh, "resets_at": None, "minutes": 300} if fh is not None else None,
            {"name": "week", "used": u.get("sd"), "resets_at": None, "minutes": 10080} if u.get("sd") is not None else None,
        ]
        return {"ok": True, "windows": [w for w in ws if w], "as_of": t,
                "note": "Recorded by the Claude desktop app every ~15 min while it runs"}
    return claude_oauth()


# ---------- Claude fallback: official usage endpoint with Claude Code's OAuth token ----------
def claude_oauth():
    try:
        raw = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", "Claude Code-credentials", "-w"],
                             capture_output=True, text=True, timeout=20).stdout.strip()
        creds = json.loads(raw)["claudeAiOauth"]
    except Exception:
        p = os.path.join(HOME, ".claude/.credentials.json")
        try:
            creds = json.load(open(p))["claudeAiOauth"]
        except Exception:
            return {"ok": False, "error": "No Claude Code login found (sign in to Claude Code once)"}
    token = creds.get("accessToken")
    exp = creds.get("expiresAt")
    if exp and exp / 1000 < NOW:
        return {"ok": False, "error": "Claude login token expired; open Claude Code once to refresh it"}
    req = urllib.request.Request("https://api.anthropic.com/api/oauth/usage", headers={
        "Authorization": "Bearer " + token,
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "agent-quota-bar",
    })
    try:
        data = json.load(urllib.request.urlopen(req, timeout=15))
    except urllib.error.HTTPError as e:
        return {"ok": False, "error": "Claude usage API HTTP %s" % e.code}
    except Exception as e:
        return {"ok": False, "error": "Claude usage API: %s" % e}
    ws = []
    for key, name in (("five_hour", "5h"), ("seven_day", "week"), ("seven_day_opus", "week Opus"), ("seven_day_sonnet", "week Sonnet")):
        v = data.get(key)
        if isinstance(v, dict) and v.get("utilization") is not None:
            ws.append(win(name, v["utilization"], iso_to_ts(v.get("resets_at"))))
    return {"ok": bool(ws), "windows": [w for w in ws if w], "as_of": NOW,
            "error": None if ws else "Claude usage API returned no windows"}


# ---------- Antigravity: ask its local language server (only while the app runs) ----------
def pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except Exception:
        return False


def antigravity():
    # Antigravity's local server writes its ports and token to ~/.gemini/antigravity/daemon/hub_<port>.json
    targets = []
    for f in sorted(glob.glob(os.path.join(HOME, ".gemini/antigravity/daemon/*.json")), key=os.path.getmtime, reverse=True):
        try:
            d = json.load(open(f))
        except Exception:
            continue
        if d.get("csrfToken") and pid_alive(d.get("pid", 0)):
            for scheme, key in (("https", "httpsPort"), ("http", "httpPort")):
                if d.get(key):
                    targets.append((scheme, d[key], d["csrfToken"]))
    # Older Antigravity builds pass the token on the command line
    ps = subprocess.run(["/bin/ps", "-axo", "pid=,command="], capture_output=True, text=True).stdout
    for line in ps.splitlines():
        if "language_server" in line and "antigravity" in line.lower():
            m = re.search(r"--csrf_token[= ](\S+)", line)
            if m:
                pid = line.strip().split()[0]
                lsof = subprocess.run(["/usr/sbin/lsof", "-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-p", pid],
                                      capture_output=True, text=True).stdout
                for port in sorted(set(re.findall(r":(\d+) \(LISTEN\)", lsof))):
                    targets += [("https", port, m.group(1)), ("http", port, m.group(1))]
    if not targets:
        return {"ok": False, "error": "Antigravity is not running (open it to see its quota)"}
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    body = json.dumps({"metadata": {"ideName": "antigravity", "extensionName": "antigravity", "locale": "en"}}).encode()
    for scheme, port, csrf in targets:
                url = "%s://127.0.0.1:%s/exa.language_server_pb.LanguageServerService/GetUserStatus" % (scheme, port)
                req = urllib.request.Request(url, data=body, headers={
                    "Content-Type": "application/json", "Connect-Protocol-Version": "1",
                    "X-Codeium-Csrf-Token": csrf})
                try:
                    data = json.load(urllib.request.urlopen(req, timeout=4, context=ctx if scheme == "https" else None))
                except Exception:
                    continue
                cfgs = (((data.get("userStatus") or {}).get("cascadeModelConfigData") or {}).get("clientModelConfigs")) or []
                fams = {}
                for c in cfgs:
                    q = c.get("quotaInfo")
                    if not q:
                        continue
                    rem = q.get("remainingFraction")
                    used = 100.0 if rem is None else (1 - float(rem)) * 100
                    fam = re.sub(r"\s*\(.*\)\s*$", "", c.get("label") or "model")
                    w = win(fam, used, iso_to_ts(q.get("resetTime")))
                    if w and (fam not in fams or w["used"] > fams[fam]["used"]):
                        fams[fam] = w
                models = sorted(fams.values(), key=lambda w: -w["used"])
                if models:
                    plan = (((data.get("userStatus") or {}).get("planStatus") or {}).get("planInfo") or {}).get("planName")
                    return {"ok": True, "windows": models, "as_of": NOW, "note": ("Plan: " + plan) if plan else None}
    return {"ok": False, "error": "Antigravity is running but did not report quota"}


out = {"collected_at": NOW}
for key, fn in (("claude", claude), ("codex", codex), ("antigravity", antigravity)):
    try:
        out[key] = fn()
    except Exception as e:
        out[key] = {"ok": False, "error": "%s: %s" % (type(e).__name__, e)}
print(json.dumps(out))
