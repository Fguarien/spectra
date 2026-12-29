// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Spectra",
    // The iPhone app is built by iPhone/project.yml from these same sources.
    platforms: [.macOS(.v14), .iOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.11.0")
    ],
    targets: [
        .executableTarget(
            name: "Spectra",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
            path: "Sources/Spectra",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SpectraTests",
            dependencies: ["Spectra"],
            path: "Tests/SpectraTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Mac only: the iPhone project takes Tests/SpectraTests whole.
        .testTarget(
            name: "SpectraMacTests",
            dependencies: ["Spectra"],
            path: "Tests/SpectraMacTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
