// swift-tools-version: 5.9
// Miniport source resolution — Foundation-only core, testable via `swift test`.
import PackageDescription

let package = Package(
    name: "MiniportCore",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        .library(name: "MiniportCore", targets: ["MiniportCore"]),
        .library(name: "MiniportContent", targets: ["MiniportContent"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "MiniportCore",
            path: "LiveContainerSwiftUI/Miniport",
            exclude: [
                "MPDevHub.swift",
                "MPDevLibrary.swift",
                "MPDiscovery.swift",
                "MPWidgetGallery.swift",
                "WidgetSupport/MiniportWidgetFace.swift",
                "WidgetSupport/WidgetData.swift",
                "Crepus/",
            ]
        ),
        .testTarget(
            name: "MiniportCoreTests",
            dependencies: ["MiniportCore"],
            path: "Tests/MiniportCoreTests"
        ),
        .target(name: "MiniportContent", dependencies: ["MiniportCore"], path: "Miniport/Content"),
        .testTarget(name: "MiniportContentTests", dependencies: ["MiniportContent"], path: "Tests/MiniportContentTests"),
    ]
)
