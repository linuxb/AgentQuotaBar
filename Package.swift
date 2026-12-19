// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AgentQuotaBar",
    platforms: [.macOS(.v14)],
    targets: [
        // Shared drawing code for the ring icons (menu bar + app icon).
        .target(name: "QuotaArt", path: "Sources/QuotaArt"),
        .executableTarget(name: "AgentQuotaBar", dependencies: ["QuotaArt"], path: "Sources/AgentQuotaBar"),
        // Build-time tool that renders AppIcon.icns.
        .executableTarget(name: "MakeIcon", dependencies: ["QuotaArt"], path: "Tools/MakeIcon"),
    ]
)
