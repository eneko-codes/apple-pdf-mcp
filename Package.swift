// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-pdf-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "PDFMCPCore"),
        .executableTarget(
            name: "apple-pdf-mcp",
            dependencies: ["PDFMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "PDFMCPCoreTests", dependencies: ["PDFMCPCore"]),
    ]
)
