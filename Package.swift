// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacTendly",
    defaultLocalization: "fr",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MacTendly", targets: ["MacTendly"]),
    ],
    targets: [
        // Moteur : modèles, sécurité des suppressions, base de connaissances. Sans interface, testable.
        .target(name: "MacTendlyKit", resources: [.process("Resources")]),
        // App SwiftUI.
        .executableTarget(name: "MacTendly", dependencies: ["MacTendlyKit"], resources: [.process("Resources")]),
        .testTarget(name: "MacTendlyKitTests", dependencies: ["MacTendlyKit"]),
    ]
)
