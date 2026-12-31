// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PadKeyboardCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PadKeyboardCore", targets: ["PadKeyboardCore"]),
    ],
    targets: [
        .target(
            name: "PadKeyboardCore",
            resources: [
                .copy("Resources/t9_dictionary.txt"),
                .copy("Resources/t9_traditional.txt"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "PadKeyboardCoreTests",
            dependencies: ["PadKeyboardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
