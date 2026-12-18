// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EasyCopyPaste",
    defaultLocalization: "zh-Hant",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "EasyCopyPaste", targets: ["EasyCopyPaste"]),
        .library(name: "EasyCopyPasteCore", targets: ["EasyCopyPasteCore"]),
    ],
    targets: [
        .target(name: "EasyCopyPasteCore"),
        .executableTarget(
            name: "EasyCopyPaste",
            dependencies: ["EasyCopyPasteCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(name: "EasyCopyPasteCoreTests", dependencies: ["EasyCopyPasteCore"]),
    ]
)
