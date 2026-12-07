// swift-tools-version: 6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [.swiftLanguageMode(.v6)]

let package = Package(
    name: "EInkReader",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "EInkReader", targets: ["EInkReader"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
    ],
    targets: [
        // Pure logic: no AppKit, SwiftUI, WebKit, PDFKit or Metal, so all of it
        // can be tested without a window server.
        .target(
            name: "EInkKit",
            dependencies: ["ZIPFoundation"],
            swiftSettings: swiftSettings,
            linkerSettings: [.linkedFramework("Accelerate")]
        ),
        .target(
            name: "EInkRender",
            dependencies: ["EInkKit"],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings,
            linkerSettings: [
                .linkedFramework("Metal"),
                .linkedFramework("PDFKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("CoreText"),
                .linkedFramework("AppKit"),
            ]
        ),
        .executableTarget(
            name: "EInkReader",
            dependencies: ["EInkRender"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "EInkTestSupport",
            dependencies: ["EInkKit", "ZIPFoundation"],
            path: "Tests/EInkTestSupport",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "EInkKitTests",
            dependencies: ["EInkKit", "EInkTestSupport"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "EInkRenderTests",
            dependencies: ["EInkRender", "EInkTestSupport"],
            swiftSettings: swiftSettings
        ),
    ]
)
