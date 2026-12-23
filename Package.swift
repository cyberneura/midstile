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
    dependencies: [
        // Pinned exactly: scripts/generate-third-party-notices.sh writes the
        // notices for this version, and make-app.sh signs the framework's
        // helpers by their paths inside it.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")
    ],
    targets: [
        // Pure geometry and decision logic. No AppKit and no Accessibility, so
        // everything in here can be unit tested without a window server.
        .target(name: "MidstileCore"),
        .executableTarget(
            name: "MidstileApp",
            dependencies: [
                "MidstileCore",
                .product(name: "Sparkle", package: "Sparkle")
            ],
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
                    "-Xlinker", "Sources/MidstileApp/Info.plist",
                    // make-app.sh puts Sparkle.framework in Contents/Frameworks.
                    "-Xlinker", "-rpath",
                    "-Xlinker", "@executable_path/../Frameworks"
                ])
            ]
        ),
        .testTarget(
            name: "MidstileCoreTests",
            dependencies: ["MidstileCore"]
        )
    ]
)
