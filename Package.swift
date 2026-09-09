// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Flow",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FlowCore", targets: ["FlowCore"]),
        .executable(name: "flow-mcp", targets: ["FlowMCP"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.11.0"),
    ],
    targets: [
        .target(name: "FlowCore"),
        .executableTarget(
            name: "FlowMCP",
            dependencies: [
                "FlowCore",
                .product(name: "MCP", package: "swift-sdk"),
            ]
        ),
        .testTarget(name: "FlowCoreTests", dependencies: ["FlowCore"]),
    ]
)
