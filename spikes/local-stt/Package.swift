// swift-tools-version: 6.2
import PackageDescription

// vendor/transcribe-cpp is bindings/swift of transcribe.cpp v0.6.0, with that release's
// TranscribeCpp.xcframework in its build-apple folder.
let package = Package(
    name: "local-stt",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: "vendor/transcribe-cpp")],
    targets: [
        .executableTarget(
            name: "local-stt",
            dependencies: [.product(name: "TranscribeCpp", package: "transcribe-cpp")],
            swiftSettings: [.swiftLanguageMode(.v5)])
    ])
