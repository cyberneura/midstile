// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "Midstile",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MidstileCore", targets: ["MidstileCore"]),
        .executable(name: "midstile-app", targets: ["MidstileApp"])
    ],
    targets: [
        // Pure geometry and decision logic. No AppKit and no Accessibility, so
        // everything in here can be unit tested without a window server.
        .target(name: "MidstileCore"),
        .executableTarget(
            name: "MidstileApp",
            dependencies: ["MidstileCore"],
            exclude: ["Info.plist"],
            resources: [.copy("Resources/MenuBarIcon.png"), .copy("Resources/MenuBarIconAwake.png")],
            linkerSettings: [
                // Embeds an Info.plist into the bare executable so that
                // `swift run midstile-app` comes up as an agent (no Dock icon).
                // The bundle a user installs uses packaging/Info.plist instead.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/MidstileApp/Info.plist"
                ])
            ]
        ),
        .testTarget(
            name: "MidstileCoreTests",
            dependencies: ["MidstileCore"]
        )
    ]
)
