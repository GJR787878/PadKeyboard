// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AllyKeyboardCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AllyKeyboardCore", targets: ["AllyKeyboardCore"]),
    ],
    targets: [
        .target(
            name: "AllyKeyboardCore",
            resources: [
                .copy("Resources/t9_dictionary.txt"),
                .copy("Resources/t9_traditional.txt"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "AllyKeyboardCoreTests",
            dependencies: ["AllyKeyboardCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
