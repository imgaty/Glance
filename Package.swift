// swift-tools-version:5.9
import PackageDescription

// macOS's own banners are drawn by SystemBannerUI, which is private: its interface, and the names of what's used of it, are
// in this folder. See MacBanner.swift.
let bannerFolder = Context.packageDirectory + "/Sources/SystemBannerUI"
let banners = SwiftSetting.unsafeFlags(["-I", bannerFolder])

let package = Package(
    name: "Glance",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "Glance", targets: ["Glance"]),
        .executable(name: "GlancePowerHelper", targets: ["GlancePowerHelper"]),
        // Loaded by /usr/bin/perl, not the app; see NowPlayingHelper.swift.
        .library(name: "GlanceNowPlaying", type: .dynamic, targets: ["NowPlayingHelper"]),
        // Glance Tray in the Share menu, an app extension inside the app; see ShareViewController.swift.
        .executable(name: "GlanceShare", targets: ["GlanceShare"]),
    ],
    dependencies: [
        // Check for Updates…: finds, downloads and installs new versions from GitHub Releases.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .executableTarget(
            name: "Glance", dependencies: ["PowerControlInterface", .product(name: "Sparkle", package: "Sparkle")], path: "Sources/Glance",
            swiftSettings: [banners],
            linkerSettings: [.unsafeFlags(["-F", bannerFolder, "-Xlinker", "-weak_framework", "-Xlinker", "SystemBannerUI"])]),
        .target(name: "PowerControlInterface", path: "Sources/PowerControlInterface"),
        .executableTarget(name: "GlancePowerHelper", dependencies: ["PowerControlInterface"], path: "Sources/GlancePowerHelper"),
        .target(name: "NowPlayingHelper", path: "Sources/NowPlayingHelper"),
        // An app extension starts in NSExtensionMain, and may use only what extensions are allowed to.
        .executableTarget(
            name: "GlanceShare", path: "Sources/GlanceShare",
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-application-extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        // The welcome tour's Live Activities in the menu bar, for macOS to draw there: a widget extension, put into the
        // app by build.sh. TourActivity.swift, which says what one is, is Glance's own file, linked to.
        .executableTarget(
            name: "GlanceLive", path: "Sources/GlanceLive",
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-application-extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        .testTarget(name: "GlanceTests", dependencies: ["Glance"], path: "Tests/GlanceTests", swiftSettings: [banners]),
    ]
)
