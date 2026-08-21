// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AjazzAK980",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AjazzKit", targets: ["AjazzKit"]),
        .library(name: "SportsKit", targets: ["SportsKit"]),
        .executable(name: "ajazzctl", targets: ["ajazzctl"]),
        .executable(name: "AjazzControl", targets: ["AjazzControl"]),
    ],
    targets: [
        .target(
            name: "AjazzKit",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
            ]
        ),
        .target(
            name: "SportsKit",
            dependencies: ["AjazzKit"],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreText"),
            ]
        ),
        .executableTarget(
            name: "AjazzControl",
            dependencies: ["AjazzKit", "SportsKit"]
        ),
        .executableTarget(
            name: "ajazzctl",
            dependencies: ["AjazzKit", "SportsKit"],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
            ]
        ),
        .testTarget(name: "AjazzKitTests", dependencies: ["AjazzKit"]),
    ]
)
