import AppKit
import QuotaArt

// Usage: MakeIcon <output.iconset> [light|dark]
// Writes the PNG sizes iconutil needs to build an .icns file.
let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: MakeIcon <dir.iconset> [light|dark]"); exit(1) }
let dir = URL(fileURLWithPath: args[1])
let dark = args.count > 2 && args[2] == "dark"
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let img = RingArt.appIconImage(pixels: px, dark: dark)
        guard let rep = img.representations.first as? NSBitmapImageRep,
              let png = rep.representation(using: .png, properties: [:]) else { exit(2) }
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try png.write(to: dir.appendingPathComponent(name))
    }
}
