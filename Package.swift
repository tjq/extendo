// swift-tools-version:5.10
// ExtendoCore exposes extendo's sync/crypto/model layer as a library so the
// (closed-source) iOS companion app can consume it. The Mac app target does
// NOT use this package — it compiles these files directly. Build this package
// for iOS only: on iOS the AppKit-only files neutralize themselves via their
// #if os(macOS) guards, while a macOS package build would need app-target-only
// settings (e.g. the bridging header) that SPM doesn't apply.
import PackageDescription

let package = Package(
    name: "ExtendoCore",
    platforms: [.iOS(.v17), .macOS("15.5")],
    products: [
        .library(name: "ExtendoCore", targets: ["ExtendoCore"])
    ],
    targets: [
        .target(
            name: "ExtendoCore",
            path: "extendo",
            exclude: [
                "Info.plist",
                "Assets.xcassets",
                "extendo.entitlements",
                "extendo-devid.entitlements",
                "extendo-Bridging-Header.h",
                "PairingWindow.swift"
            ]
        )
    ]
)
