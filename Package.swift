// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Clarity",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Clarity", targets: ["Clarity"])
    ],
    targets: [
        .executableTarget(
            name: "Clarity",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
