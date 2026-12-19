import SwiftUI

/// The popover panel, matching the artifact UI.
struct PanelView: View {
    @ObservedObject var store: QuotaStore
    @Environment(\.colorScheme) private var scheme
    /// Reports the natural content height so the panel can size itself.
    var onHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        let p = Palette(scheme)
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                header(p)
                HStack(alignment: .top, spacing: 6) {
                    ForEach(Agent.allCases) { a in RingGauge(store: store, agent: a, p: p) }
                }
                .padding(.horizontal, 12).padding(.top, 8)
                ModePicker(mode: $store.mode, p: p).padding(.top, 14).padding(.bottom, 4)
                VStack(spacing: 8) {
                    ForEach(Agent.allCases) { a in AgentCard(store: store, agent: a, p: p) }
                    SettingsCard(store: store, open: $store.settingsOpen, p: p)
                }
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 14)
            }
            .background(GeometryReader { g in
                Color.clear.preference(key: HeightKey.self, value: g.size.height)
            })
        }
        .onPreferenceChange(HeightKey.self) { h in onHeight(h) }
        .background(background(p))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.line, lineWidth: 1))
        .foregroundStyle(p.ink)
        .font(.system(size: 14))
    }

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
        HStack(spacing: 10) {
            Text("Agent quota").font(.system(size: 14, weight: .semibold))
            Spacer()
            HStack(spacing: 8) {
                let dot: Color = store.status == .ok ? p.ok : store.status == .busy ? p.accent : p.dim
                Circle().fill(dot).frame(width: 7, height: 7)
                    .shadow(color: store.status == .idle ? .clear : dot, radius: 4)
                Text(store.statusText).font(.system(size: 12)).foregroundStyle(p.dim).monospacedDigit()
                Button { store.refresh() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .medium))
                        .rotationEffect(.degrees(store.status == .busy ? 360 : 0))
                        .animation(store.status == .busy ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                   : .default, value: store.status == .busy)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 9).fill(p.panel2))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(p.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Refresh now")
                .accessibilityLabel("Refresh now")
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: ring gauge

struct RingGauge: View {
    @ObservedObject var store: QuotaStore
    let agent: Agent
    let p: Palette

    var body: some View {
        let r = store.results[agent]
        let w = store.window(for: agent)
        let pct = w?.left ?? 0
        VStack(spacing: 0) {
            GeometryReader { g in
                let s = min(g.size.width, g.size.height) / 120
                ZStack {
                    Circle().stroke(p.line, style: StrokeStyle(lineWidth: 1.2 * s, dash: [0.6 / 300 * 2 * .pi * 57 * s, 4.4 / 300 * 2 * .pi * 57 * s]))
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
                    VStack(spacing: 1 * s) {
                        Text(w.map { "\(Int($0.left.rounded()))" } ?? "–")
                            .font(.system(size: 30 * s, weight: .light)).tracking(-0.9 * s).monospacedDigit()
                            .contentTransition(.numericText())
                        Text(w == nil ? " " : "% LEFT").font(.system(size: 10 * s)).tracking(0.2).foregroundStyle(p.dim)
                    }
                    .offset(y: 4 * s)
                }
                .frame(width: g.size.width, height: g.size.height)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 150)
            Text(agent.name).font(.system(size: 14, weight: .semibold)).padding(.top, 6)
            Group {
                if let w { Text(w.label).lineLimit(1) }
                Text(subtitle(w, r)).lineLimit(1)
            }
            .font(.system(size: 12)).foregroundStyle(p.dim).monospacedDigit()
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
    @Binding var mode: DisplayMode
    let p: Palette

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DisplayMode.allCases) { m in
                let on = m == mode
                Button { withAnimation(.easeOut(duration: 0.15)) { mode = m } } label: {
                    Text(m.title).font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? p.bg : p.dim)
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? p.ink : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11).fill(p.panel2))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(p.line))
    }
}

// MARK: agent card

struct AgentCard: View {
    @ObservedObject var store: QuotaStore
    let agent: Agent
    let p: Palette

    var body: some View {
        let r = store.results[agent]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(p.main(agent)).frame(width: 8, height: 8).shadow(color: p.main(agent), radius: 4)
                Text(agent.name).font(.system(size: 13, weight: .semibold))
                Spacer()
                if let a = r?.asOf { Text(Fmt.ago(a, now: store.now)).font(.system(size: 12)).foregroundStyle(p.dim) }
            }
            if let r {
                if r.ok {
                    ForEach(r.windows, id: \.name) { w in row(w) }
                    if let n = r.note { Text(n).font(.system(size: 12)).foregroundStyle(p.dim).padding(.top, 9) }
                } else {
                    Text(r.error ?? "Could not read").font(.system(size: 12)).foregroundStyle(p.main(.claude))
                        .padding(.top, 8)
                }
            } else {
                Text("Not read yet.").font(.system(size: 12)).foregroundStyle(p.dim).padding(.top, 9)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(p.line))
    }

    private func row(_ w: QuotaWindow) -> some View {
        HStack(spacing: 10) {
            Text(w.label).foregroundStyle(p.dim).lineLimit(1).truncationMode(.tail)
                .frame(width: 92, alignment: .leading).help(w.label)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.track)
                    Capsule().fill(LinearGradient(colors: [p.light(agent), p.main(agent)], startPoint: .leading,
                                                  endPoint: .trailing))
                        .frame(width: g.size.width * w.left / 100)
                        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9), value: w.left)
                }
            }
            .frame(height: 6)
            HStack(spacing: 6) {
                Text("\(Int(w.left.rounded()))%")
                if let t = w.resetsAt {
                    Text(Fmt.duration(t.timeIntervalSince(store.now))).foregroundStyle(p.dim)
                }
            }
            .monospacedDigit().lineLimit(1).fixedSize()
        }
        .font(.system(size: 12))
        .padding(.top, 9)
    }
}

// MARK: settings

struct SettingsCard: View {
    @ObservedObject var store: QuotaStore
    @Binding var open: Bool
    let p: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                HStack {
                    Text("Settings").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(p.dim).rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if open {
                VStack(spacing: 8) {
                    option("Auto refresh") {
                        Picker("", selection: $store.everyMinutes) {
                            ForEach([1, 2, 5, 15], id: \.self) { Text("Every \($0) min").tag($0) }
                        }
                    }
                    option("Notify when remaining drops below") {
                        Picker("", selection: $store.alertBelow) {
                            Text("Off").tag(0)
                            ForEach([10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                        }
                    }
                    option("Numbers in menu bar") {
                        Toggle("", isOn: $store.showNumbers).toggleStyle(.switch).controlSize(.small)
                    }
                    option("Open at login") {
                        Toggle("", isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) }))
                            .toggleStyle(.switch).controlSize(.small)
                    }
                }
                .padding(.top, 10)
                Text("Everything is read on this Mac and nothing is uploaded. Claude: usage the Claude desktop app records every ~15 min. Codex: your latest session log. Antigravity: asked live while it is open.")
                    .font(.system(size: 12)).foregroundStyle(p.dim).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 9)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(p.line))
    }

    private func option<C: View>(_ label: String, @ViewBuilder control: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 12)).foregroundStyle(p.dim)
            Spacer(minLength: 0)
            control().labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
        }
        .frame(minHeight: 26)
    }
}
