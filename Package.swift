// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InviteToCal",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "InviteToCal", path: "Sources/InviteToCal"),
    ],
    swiftLanguageModes: [.v5]
)
