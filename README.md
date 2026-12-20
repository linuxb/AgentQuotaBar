# AgentQuotaBar

A macOS menu bar app that shows how much usage quota is left in **Claude**, **Codex** and **Antigravity**.

- **Menu bar icon**: three concentric rings — outer Claude (coral), middle Codex (blue), inner Antigravity (gold).
  Each arc is as long as that agent's remaining share. Optional text such as `C84 X86 A100`.
- **Left click**: a panel with ring gauges, a Tightest / 5-hour / Weekly toggle, one card per agent with
  every window and its reset countdown, and Settings (font, auto refresh, low-quota alerts, numbers in the
  menu bar, open at login).
- **Right click**: a native menu with each agent's remaining share, Refresh now, Show panel,
  the "Menu bar shows" choice and Quit.
- The panel font is a setting (Settings → Font): any installed font family. The default is
  **Anthropic Sans**, which is not shipped with this repo: the app loads it at runtime from the Claude
  desktop app's own resources (`/Applications/Claude.app/Contents/Resources/fonts`). Without the Claude app it
  falls back to the system font. IBM Plex Mono is bundled (SIL Open Font License, `Resources/Fonts/OFL.txt`).
- Follows macOS light and dark mode (panel, menu bar icon and app icon). No Dock icon.
- Sends a notification once each time an agent's selected window drops below the alert threshold.

## Build and run

Requires macOS 14+ and the Xcode Command Line Tools (Swift 5.10 or later).

```bash
./build.sh             # builds build/AgentQuotaBar.app (ad-hoc signed)
open build/AgentQuotaBar.app
./build.sh --install   # also copies it to ~/Applications and launches it
```

"Open at login" is a switch in the panel's Settings, off until you turn it on.

`AgentQuotaBar --snapshot <dir> [--settings] [--font <family>]` renders the panel and menu bar icon in both
appearances to PNG files using live data, then exits, without touching your settings. Handy for checking the UI.

## Where the data comes from

Everything is read on this Mac. Nothing is uploaded and no login credentials are read.

| Agent | Source |
|---|---|
| Claude | `~/Library/Application Support/Claude/plan-usage-history.json`, which the Claude desktop app writes about every 15 min while it runs. The newest sample gives the 5-hour (`u.fh`) and weekly (`u.sd`) usage. If that sample is older than 5 hours the 5-hour window counts as unused. No reset time is available. |
| Codex | Live from your account, the same numbers the Codex app shows: the app runs the codex CLI (bundled in `ChatGPT.app`, `Codex.app`, or on the PATH) as `codex app-server` and calls `account/rateLimits/read`. `primary` is the 5-hour window, `secondary` the weekly one; the plan and monthly credits go in the card's note. The codex CLI signs in by itself, so this app never reads its credentials. If the CLI is missing or does not answer within 15 s, the app falls back to the newest `"rate_limits"` line in `~/.codex/sessions/**/*.jsonl`, which only covers Codex use on this Mac. |
| Antigravity | Asked live from its local language server: the port and CSRF token come from `~/.gemini/antigravity/daemon/hub_*.json`, then the read-only `RetrieveUserQuotaSummary` and `GetUserStatus` calls go to `127.0.0.1` (its self-signed certificate is trusted for 127.0.0.1 only). The quota summary gives the Gemini group's shared 5-hour and weekly limits; the plan name comes from the user status. Builds without the summary fall back to per-model quota (5-hour only). Only Gemini models are shown. Only works while Antigravity is open. |

"Tightest" shows each agent's window with the least left.

## Layout

- `Sources/AgentQuotaBar/Collectors.swift` — the three data readers
- `Sources/AgentQuotaBar/QuotaStore.swift` — state, settings (UserDefaults), refresh timer, alerts
- `Sources/AgentQuotaBar/PanelView.swift`, `Theme.swift` — the SwiftUI panel and its light/dark palette
- `Sources/AgentQuotaBar/AppDelegate.swift`, `PanelWindow.swift` — status item, menu, popover-style panel
- `Sources/QuotaArt/RingArt.swift` — ring drawing shared by the menu bar icon and the app icon
- `Tools/MakeIcon` — renders `AppIcon.icns` at build time
- `Resources/Fonts` — IBM Plex Mono Light / Regular / Medium / SemiBold, registered at launch

The Finder icon is the aluminium version, since switching a bundle icon by appearance needs Xcode's asset
compiler; the running app switches to the graphite version in dark mode.
