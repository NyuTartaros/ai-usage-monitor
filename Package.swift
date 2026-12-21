// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIUsageMonitor",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "UsageCore"),
        .executableTarget(name: "AIUsageMonitor", dependencies: ["UsageCore"]),
        // A plain executable instead of XCTest, so checks run with only the Command Line Tools installed.
        .executableTarget(name: "CoreChecks", dependencies: ["UsageCore"]),
    ]
)
