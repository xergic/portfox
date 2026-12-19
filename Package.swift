// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Portfox",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "PortfoxKit", targets: ["PortfoxKit"]),
        .executable(name: "portfox-scan", targets: ["portfox-scan"]),
        .executable(name: "portfox", targets: ["portfox"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "1.0.0")
    ],
    targets: [
        .target(
            name: "PortfoxKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "portfox-scan",
            dependencies: ["PortfoxKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "portfox",
            dependencies: ["PortfoxKit", .product(name: "MCP", package: "swift-sdk")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "PortfoxKitTests",
            dependencies: ["PortfoxKit", "portfox"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
