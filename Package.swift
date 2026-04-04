// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "R1Remote",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "R1Remote",
            path: "R1Remote/R1Remote",
            exclude: [
                "Assets.xcassets",
                "Info.plist",
                "R1Remote.entitlements"
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
