// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FileTriage",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FileTriageCore", targets: ["FileTriageCore"]),
        .executable(name: "FileTriage", targets: ["FileTriage"])
    ],
    targets: [
        .target(name: "FileTriageCore", path: "Sources/Core", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "FileTriage", dependencies: ["FileTriageCore"], path: "Sources/App"),
        .testTarget(name: "FileTriageCoreTests", dependencies: ["FileTriageCore"], path: "Tests")
    ]
)
