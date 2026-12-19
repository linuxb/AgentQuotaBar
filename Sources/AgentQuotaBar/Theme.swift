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

/// Font weights the UI uses.
enum TypeWeight: Hashable { case light, regular, medium, semibold }

/// The user's chosen font family, with the bundled and borrowed fonts registered at launch.
enum Typeface {
    static let system = "System"
    static let anthropicSans = "Anthropic Sans"
    static let defaultFamily = anthropicSans
    /// Shown first in the font menu.
    static let suggested = [anthropicSans, system, "SF Mono", "IBM Plex Mono", "Helvetica Neue", "Menlo"]

    /// Registers IBM Plex Mono (bundled, OFL) and Anthropic Sans. Anthropic Sans is not redistributed:
    /// it is loaded from the Claude desktop app's own resources when that app is installed.
    static func register() {
        var dirs: [URL] = []
        if let r = Bundle.main.resourceURL { dirs.append(r.appendingPathComponent("Fonts")) }
        for app in ["/Applications/Claude.app", NSHomeDirectory() + "/Applications/Claude.app"] {
            dirs.append(URL(fileURLWithPath: app + "/Contents/Resources/fonts"))
        }
        for dir in dirs {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where ["ttf", "otf"].contains(f.pathExtension.lowercased()) {
                let name = f.lastPathComponent
                guard name.hasPrefix("IBMPlexMono") || name.hasPrefix("AnthropicSans-Romans") else { continue }
                CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
            }
        }
    }

    static func isAvailable(_ family: String) -> Bool {
        family == system || NSFontManager.shared.availableMembers(ofFontFamily: family)?.isEmpty == false
    }

    /// Installed font families, without hidden system ones.
    static var allFamilies: [String] {
        NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }.sorted()
    }

    private static var cache: [String: NSFont] = [:]

    /// Resolves a family + weight to a concrete font, falling back to the system font.
    static func nsFont(_ family: String, _ size: CGFloat, _ w: TypeWeight = .regular) -> NSFont {
        let key = "\(family)|\(size)|\(w)"
        if let f = cache[key] { return f }
        let sys: NSFont.Weight = switch w { case .light: .light; case .regular: .regular; case .medium: .medium; case .semibold: .semibold }
        // NSFontManager weight scale: 3 light, 5 regular, 6 medium, 8 semibold.
        let mw: Int = switch w { case .light: 3; case .regular: 5; case .medium: 6; case .semibold: 8 }
        var font: NSFont?
        if family == "SF Mono" {
            font = .monospacedSystemFont(ofSize: size, weight: sys)
        } else if family != system {
            font = NSFontManager.shared.font(withFamily: family, traits: [], weight: mw, size: size)
        }
        let result = font ?? .systemFont(ofSize: size, weight: sys)
        cache[key] = result
        return result
    }
}

/// Builds SwiftUI fonts in the chosen family. Passed down the view tree through the environment.
struct Typo {
    var family: String = Typeface.defaultFamily
    func callAsFunction(_ size: CGFloat, _ w: TypeWeight = .regular) -> Font {
        Font(Typeface.nsFont(family, size, w)).monospacedDigit()
    }
}

private struct TypoKey: EnvironmentKey { static let defaultValue = Typo() }

extension EnvironmentValues {
    var typo: Typo {
        get { self[TypoKey.self] }
        set { self[TypoKey.self] = newValue }
    }
}
