// swift-tools-version: 6.2
import PackageDescription

// macOS 27: AnalyzerInputConverter does not exist on 26.
// Only the input method. build.sh compiles the other tools in this folder one by one.
let package = Package(
    name: "YappSpike",
    platforms: [.macOS("27.0")],
    dependencies: [.package(path: "../local-stt/vendor/transcribe-cpp")],
    targets: [
        .executableTarget(
            name: "YappSpike",
            dependencies: [.product(name: "TranscribeCpp", package: "transcribe-cpp")],
            path: ".",
            sources: ["IME.swift", "Recognizer.swift", "FinalPass.swift", "Spellings.swift", "Phrases.swift", "Pill.swift", "Microphone.swift"],
            swiftSettings: [.swiftLanguageMode(.v5)])
    ])
