import AppKit
import CoreText
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
}

/// The artifact's CSS variables, for light (aluminium) and dark (graphite).
struct Palette {
    let bg, panel, panel2, ink, dim, line, track, glow, glow2: Color
    let accent = Color(hex: 0xff4f00)
    let ok = Color(hex: 0x2fd27a)
    private let agent: [Agent: (Color, Color)]

    /// Main colour and gradient start colour for an agent.
    func main(_ a: Agent) -> Color { agent[a]!.0 }
    func light(_ a: Agent) -> Color { agent[a]!.1 }

    init(_ scheme: ColorScheme) {
        let d = scheme == .dark
        bg = Color(hex: d ? 0x0b0d10 : 0xeceef1)
        panel = Color(hex: d ? 0x14171c : 0xffffff)
        panel2 = Color(hex: d ? 0x1a1e25 : 0xf4f5f7)
        ink = Color(hex: d ? 0xeef1f5 : 0x101216)
        dim = Color(hex: d ? 0x8d95a1 : 0x5b616a)
        line = Color(hex: d ? 0x252a32 : 0xd9dce1)
        track = Color(hex: d ? 0x222730 : 0xe1e4e8)
        glow = d ? Color(.sRGB, red: 1, green: 110 / 255, blue: 60 / 255, opacity: 0.14)
                 : Color(.sRGB, red: 1, green: 120 / 255, blue: 60 / 255, opacity: 0.10)
        glow2 = d ? Color(.sRGB, red: 60 / 255, green: 170 / 255, blue: 1, opacity: 0.10)
                  : Color(.sRGB, red: 40 / 255, green: 150 / 255, blue: 1, opacity: 0.08)
        agent = [
            .claude: (Color(hex: d ? 0xff7d55 : 0xe0532a), Color(hex: d ? 0xffb36b : 0xf59a3c)),
            .codex: (Color(hex: d ? 0x45b6ff : 0x0a7fd1), Color(hex: d ? 0x7fe3ff : 0x22b2c8)),
            .antigravity: (Color(hex: d ? 0xffc53d : 0xc78600), Color(hex: d ? 0xfff08a : 0xe2b400)),
        ]
    }
}

/// IBM Plex Mono, bundled in Contents/Resources/Fonts and registered at launch.
enum Plex {
    enum Weight { case light, regular, medium, semibold }

    static func name(_ w: Weight) -> String {
        switch w {
        case .light: "IBMPlexMono-Light"
        case .regular: "IBMPlexMono"
        case .medium: "IBMPlexMono-Medium"
        case .semibold: "IBMPlexMono-SemiBold"
        }
    }

    /// Registers the bundled font files for this process only.
    static func register() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
        }
    }

    static func nsFont(_ size: CGFloat, _ w: Weight = .regular) -> NSFont {
        NSFont(name: name(w), size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

extension Font {
    static func plex(_ size: CGFloat, _ w: Plex.Weight = .regular) -> Font {
        .custom(Plex.name(w), fixedSize: size)
    }
}
