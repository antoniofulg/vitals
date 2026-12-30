// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Vitals",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "VitalsCore", targets: ["VitalsCore"]),
        .library(name: "VitalsUI", targets: ["VitalsUI"]),
        .executable(name: "Vitals", targets: ["Vitals"])
    ],
    targets: [
        .target(
            name: "VitalsCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Foundation")
            ]
        ),
        .target(
            name: "VitalsUI",
            dependencies: ["VitalsCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "Vitals",
            dependencies: ["VitalsCore", "VitalsUI"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "VitalsCoreTests",
            dependencies: ["VitalsCore", "VitalsUI"]
        )
    ]
)
