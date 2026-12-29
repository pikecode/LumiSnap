// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LumiSnap",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LumiSnapCore", targets: ["LumiSnapCore"]),
        .executable(name: "LumiSnap", targets: ["LumiSnap"])
    ],
    targets: [
        .target(
            name: "LumiSnapCore",
            dependencies: [],
            path: "Sources/LumiSnapCore"
        ),
        .executableTarget(
            name: "LumiSnap",
            dependencies: ["LumiSnapCore"],
            path: "Sources/LumiSnap",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "LumiSnapTests",
            dependencies: ["LumiSnapCore"],
            path: "Tests/LumiSnapTests"
        ),
        .testTarget(
            name: "LumiSnapAppTests",
            dependencies: ["LumiSnap", "LumiSnapCore"],
            path: "Tests/LumiSnapAppTests"
        )
    ]
)
