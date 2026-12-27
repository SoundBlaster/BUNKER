// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DialogSearch",
    platforms: [.macOS(.v15)],
    products: [.library(name: "DialogSearch", targets: ["DialogSearch"])],
    dependencies: [.package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "1.0.0")],
    targets: [
        .target(name: "DialogSearch", dependencies: [.product(name: "MCP", package: "swift-sdk")]),
        .testTarget(name: "DialogSearchTests", dependencies: ["DialogSearch"])
    ]
)
