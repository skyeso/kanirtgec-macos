// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kanirtgec", defaultLocalization: "tr", platforms: [.macOS(.v13)],
    products: [.executable(name: "Kanirtgec", targets: ["Kanirtgec"])],
    targets: [.target(name: "Core", linkerSettings: [.linkedLibrary("sqlite3")]),
              .executableTarget(name: "Kanirtgec", dependencies: ["Core"]),
              .testTarget(name: "CoreTests", dependencies: ["Core"])]
)
