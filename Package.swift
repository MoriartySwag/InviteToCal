// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InviteToCal",
    platforms: [.macOS("26.0")],
    targets: [
        // Reading messages, date/time parsing, the code checks, and calendar helpers. No UI.
        .target(name: "InviteCore", path: "Sources/InviteCore"),
        // The app.
        .executableTarget(name: "InviteToCal", dependencies: ["InviteCore"], path: "Sources/InviteToCal"),
        // Runs every samples/*.txt through the reader and compares with samples/*.expected.json.
        .executableTarget(name: "reader-eval", dependencies: ["InviteCore"], path: "Sources/reader-eval"),
        // Fast checks of the pure logic (no model, no calendar access).
        .executableTarget(name: "core-check", dependencies: ["InviteCore"], path: "Sources/core-check"),
    ],
    swiftLanguageModes: [.v5]
)
