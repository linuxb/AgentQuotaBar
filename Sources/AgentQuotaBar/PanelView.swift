import SwiftUI

/// The popover panel, matching the artifact UI in a compact layout, set in the user's chosen font.
struct PanelView: View {
    @Environment(\.typo) private var t
    @ObservedObject var store: QuotaStore
    @Environment(\.colorScheme) private var scheme
    /// Reports the natural content height so the panel can size itself.
    var onHeight: (CGFloat) -> Void = { _ in }
    /// Off for offscreen snapshots, which can't render a ScrollView.
    var scrollable = true

    var body: some View {
        let p = Palette(scheme)
        Group {
            if scrollable {
                ScrollView(.vertical, showsIndicators: false) { content(p) }
            } else {
                content(p)
            }
        }
        .onPreferenceChange(HeightKey.self) { h in onHeight(h) }
        .background(background(p))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.line, lineWidth: 1))
        .foregroundStyle(p.ink)
        .font(typo(11))
        .environment(\.typo, typo)
    }

    private func content(_ p: Palette) -> some View {
            VStack(spacing: 0) {
                header(p)
                HStack(alignment: .top, spacing: 4) {
                    ForEach(Agent.allCases) { a in RingGauge(store: store, agent: a, p: p) }
                }
                .padding(.horizontal, 10).padding(.top, 6)
                ModePicker(mode: $store.mode, p: p).padding(.top, 10)
                VStack(spacing: 6) {
                    ForEach(Agent.allCases) { a in AgentCard(store: store, agent: a, p: p) }
                    SettingsCard(store: store, open: $store.settingsOpen, p: p)
                }
                .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 10)
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: HeightKey.self, value: g.size.height)
            })
    }

    private var typo: Typo { Typo(family: store.fontFamily) }

    private func background(_ p: Palette) -> some View {
        GeometryReader { g in
            ZStack {
                p.bg
                // Two soft radial glows: warm top-left, cool top-right (strongest in dark mode).
                Ellipse().fill(RadialGradient(colors: [p.glow, p.glow.opacity(0)], center: .center,
                                              startRadius: 0, endRadius: g.size.width * 0.63))
                    .frame(width: g.size.width * 1.8, height: g.size.width * 1.2)
                    .position(x: g.size.width * 0.15, y: 0)
                Ellipse().fill(RadialGradient(colors: [p.glow2, p.glow2.opacity(0)], center: .center,
                                              startRadius: 0, endRadius: g.size.width * 0.56))
                    .frame(width: g.size.width * 1.6, height: g.size.width * 1.1)
                    .position(x: g.size.width, y: g.size.width * 0.1)
            }
        }
    }

    private func header(_ p: Palette) -> some View {
        HStack(spacing: 8) {
            Text("Agent quota").font(typo(12, .semibold))
            Spacer()
            HStack(spacing: 6) {
                let dot: Color = store.status == .ok ? p.ok : store.status == .busy ? p.accent : p.dim
                Circle().fill(dot).frame(width: 6, height: 6)
                    .shadow(color: store.status == .idle ? .clear : dot, radius: 3)
                Text(store.statusText).font(typo(10)).foregroundStyle(p.dim)
                Button { store.refresh() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
                        .rotationEffect(.degrees(store.status == .busy ? 360 : 0))
                        .animation(store.status == .busy ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                   : .default, value: store.status == .busy)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 7).fill(p.panel2))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(p.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Refresh now")
                .accessibilityLabel("Refresh now")
            }
        }
        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: ring gauge

struct RingGauge: View {
    @Environment(\.typo) private var t
    @ObservedObject var store: QuotaStore
    let agent: Agent
    let p: Palette
    static let size: CGFloat = 78

    var body: some View {
        let r = store.results[agent]
        let w = store.window(for: agent)
        let pct = w?.left ?? 0
        let s = Self.size / 120
        VStack(spacing: 0) {
            ZStack {
                Circle().stroke(p.line, style: StrokeStyle(lineWidth: 1.2 * s,
                                                           dash: [0.6 / 300 * 2 * .pi * 57 * s, 4.4 / 300 * 2 * .pi * 57 * s]))
                    .frame(width: 114 * s, height: 114 * s)
                Circle().stroke(p.track, lineWidth: 9 * s).frame(width: 94 * s, height: 94 * s)
                Circle()
                    .trim(from: 0, to: w == nil ? 0 : max(pct, 0.5) / 100)
                    .stroke(LinearGradient(colors: [p.light(agent), p.main(agent)], startPoint: .topLeading,
                                           endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 9 * s, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 94 * s, height: 94 * s)
                    .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9), value: pct)
                VStack(spacing: 0) {
                    Text(w.map { "\(Int($0.left.rounded()))" } ?? "–")
                        .font(t(21, .light)).tracking(-0.6)
                        .contentTransition(.numericText())
                    Text(w == nil ? " " : "% LEFT").font(t(7.5)).tracking(0.3).foregroundStyle(p.dim)
                }
                .offset(y: 2)
            }
            .frame(width: Self.size, height: Self.size)
            Text(agent.name).font(t(11, .semibold)).padding(.top, 4)
            Group {
                if let w { Text(w.label) }
                Text(subtitle(w, r))
            }
            .font(t(9.5)).foregroundStyle(p.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(agent.name) \(Int(pct.rounded()))% left")
    }

    private func subtitle(_ w: QuotaWindow?, _ r: AgentResult?) -> String {
        guard let w else { return r?.ok == false ? "no data" : " " }
        if let t = w.resetsAt { return "resets in " + Fmt.duration(t.timeIntervalSince(store.now)) }
        if let a = r?.asOf { return "updated " + Fmt.ago(a, now: store.now) }
        return " "
    }
}

// MARK: mode toggle

struct ModePicker: View {
    @Environment(\.typo) private var t
    @Binding var mode: DisplayMode
    let p: Palette

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DisplayMode.allCases) { m in
                let on = m == mode
                Button { withAnimation(.easeOut(duration: 0.15)) { mode = m } } label: {
                    Text(m.title).font(t(10, on ? .semibold : .regular))
                        .foregroundStyle(on ? p.bg : p.dim)
                        .padding(.horizontal, 10).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(on ? p.ink : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(p.panel2))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.line))
    }
}

// MARK: agent card

struct AgentCard: View {
    @Environment(\.typo) private var t
    @ObservedObject var store: QuotaStore
    let agent: Agent
    let p: Palette

    var body: some View {
        let r = store.results[agent]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(p.main(agent)).frame(width: 6, height: 6).shadow(color: p.main(agent), radius: 3)
                Text(agent.name).font(t(11, .semibold))
                Spacer()
                if let a = r?.asOf { Text(Fmt.ago(a, now: store.now)).font(t(9.5)).foregroundStyle(p.dim) }
            }
            if let r {
                if r.ok {
                    ForEach(r.windows, id: \.name) { w in row(w) }
                    if let n = r.note { Text(n).font(t(9.5)).foregroundStyle(p.dim).padding(.top, 6) }
                } else {
                    Text(r.error ?? "Could not read").font(t(10)).foregroundStyle(p.main(.claude))
                        .padding(.top, 6)
                }
            } else {
                Text("Not read yet.").font(t(10)).foregroundStyle(p.dim).padding(.top, 6)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.line))
    }

    private func row(_ w: QuotaWindow) -> some View {
        HStack(spacing: 8) {
            Text(w.label).foregroundStyle(p.dim).lineLimit(1).truncationMode(.tail)
                .frame(width: 100, alignment: .leading).help(w.label)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.track)
                    Capsule().fill(LinearGradient(colors: [p.light(agent), p.main(agent)], startPoint: .leading,
                                                  endPoint: .trailing))
                        .frame(width: g.size.width * w.left / 100)
                        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9), value: w.left)
                }
            }
            .frame(height: 4)
            HStack(spacing: 5) {
                Text("\(Int(w.left.rounded()))%").frame(minWidth: 30, alignment: .trailing)
                Text(w.resetsAt.map { Fmt.duration($0.timeIntervalSince(store.now)) } ?? "")
                    .foregroundStyle(p.dim).frame(minWidth: 42, alignment: .trailing)
            }
            .lineLimit(1).fixedSize()
        }
        .font(t(10))
        .padding(.top, 5)
    }
}

// MARK: settings

struct SettingsCard: View {
    @Environment(\.typo) private var t
    @ObservedObject var store: QuotaStore
    @Binding var open: Bool
    let p: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                HStack {
                    Text("Settings").font(t(11, .semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(p.dim).rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                VStack(spacing: 4) {
                    option("Font") { fontMenu }
                    option("Auto refresh") {
                        dropdown(store.everyMinutes, [1, 2, 5, 15], { "Every \($0) min" }) { store.everyMinutes = $0 }
                    }
                    option("Notify below") {
                        dropdown(store.alertBelow, [0, 10, 20, 30], { $0 == 0 ? "Off" : "\($0)%" }) { store.alertBelow = $0 }
                    }
                    option("Numbers in menu bar") {
                        PillSwitch(isOn: $store.showNumbers, p: p)
                    }
                    option("Open at login") {
                        PillSwitch(isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) }), p: p)
                    }
                }
                .padding(.top, 6)
                Text("Everything is read on this Mac and nothing is uploaded. Claude: usage the Claude desktop app records every ~15 min. Codex: your latest session log. Antigravity: asked live while it is open.")
                    .font(t(9.5)).foregroundStyle(p.dim).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.line))
    }

    /// Suggested families first, then every installed family in a submenu.
    private var fontMenu: some View {
        let current = store.fontFamily
        let missing = !Typeface.isAvailable(current)
        return Menu {
            ForEach(Typeface.suggested.filter(Typeface.isAvailable), id: \.self) { f in fontItem(f, current) }
            Divider()
            Menu("All fonts") {
                ForEach(Typeface.allFamilies, id: \.self) { f in fontItem(f, current) }
            }
        } label: {
            dropdownLabel(missing ? current + " (not found)" : current)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(missing ? "This font isn't on this Mac; the system font is used instead." : "Font used in this panel")
    }

    @ViewBuilder private func fontItem(_ f: String, _ current: String) -> some View {
        Button { store.fontFamily = f } label: {
            if f == current { Label(f, systemImage: "checkmark") } else { Text(f) }
        }
    }

    private func dropdownLabel(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text).font(t(10)).foregroundStyle(p.ink).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 7, weight: .semibold)).foregroundStyle(p.dim)
        }
        .padding(.horizontal, 7).frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 6).fill(p.panel2))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(p.line))
        .contentShape(Rectangle())
    }

    private func option<C: View>(_ label: String, @ViewBuilder control: () -> C) -> some View {
        HStack(spacing: 8) {
            Text(label).font(t(10)).foregroundStyle(p.dim)
            Spacer(minLength: 0)
            control()
        }
        .frame(minHeight: 22)
    }

    /// A select-like dropdown drawn in the chosen font (a native Picker would use the system font).
    private func dropdown(_ value: Int, _ values: [Int], _ title: @escaping (Int) -> String,
                          set: @escaping (Int) -> Void) -> some View {
        Menu {
            ForEach(values, id: \.self) { v in
                Button { set(v) } label: { if v == value { Label(title(v), systemImage: "checkmark") } else { Text(title(v)) } }
            }
        } label: {
            dropdownLabel(title(value))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// A small on/off switch drawn in the panel's palette.
struct PillSwitch: View {
    @Binding var isOn: Bool
    let p: Palette

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? p.accent : p.track)
                    .overlay(Capsule().strokeBorder(isOn ? p.accent : p.line))
                Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
            }
            .frame(width: 28, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}
