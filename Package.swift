// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Transcriptor",
    platforms: [.macOS(.v15)],
    dependencies: [
        // Solo reconocimiento y separación de voces, sin voz sintética.
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: ["Diarizer"]),
    ],
    targets: [
        .target(name: "TranscriptorBase"),
        .target(name: "TranscriptorVoz", dependencies: [
            "TranscriptorBase", .product(name: "FluidAudio", package: "FluidAudio"),
        ]),
        .executableTarget(name: "Transcriptor", dependencies: ["TranscriptorBase", "TranscriptorVoz"]),
        .testTarget(name: "TranscriptorBaseTests", dependencies: ["TranscriptorBase"]),
        .testTarget(name: "TranscriptorVozTests", dependencies: ["TranscriptorVoz"]),
    ],
    swiftLanguageModes: [.v5]
)
