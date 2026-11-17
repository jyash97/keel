// swift-tools-version:5.9
// Package manifest: the targets of Keel (called Tend before v0.9.0).
//   KeelCore       - library with all logic (no UI frameworks), unit tested
//   Keel           - the menu bar app (AppKit glue, view models, SwiftUI views)
//   KeelCoreTests  - XCTest tests for KeelCore
//   KeelTests      - XCTest tests for the pure code in the app target (`@testable import Keel`)
import PackageDescription

let package = Package(
    name: "Keel",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Keel", targets: ["Keel"])
    ],
    targets: [
        .target(
            name: "KeelCore",
            exclude: [
                "Accounts/README.md", "Analytics/README.md", "Ask/README.md", "Awake/README.md", "Codex/README.md",
                "Core/README.md", "Docker/README.md", "Leftovers/README.md",
                "Library/README.md", "Memory/README.md",
                "Migration/README.md", "Onboarding/README.md",
                "SessionLimits/README.md", "Sessions/README.md", "Updates/README.md",
                "Usage/README.md", "Workspace/README.md"
            ],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "Keel",
            dependencies: ["KeelCore"],
            exclude: [
                "Accounts/README.md", "Analytics/README.md", "App/README.md", "Ask/README.md", "Awake/README.md",
                "DesignSystem/README.md", "Library/README.md",
                "Memory/README.md", "Now/README.md", "Onboarding/README.md", "Panel/README.md", "SessionLimits/README.md",
                "Sessions/README.md", "Settings/README.md", "Store/README.md",
                "Updates/README.md", "Usage/README.md", "Workspace/README.md"
            ],
            linkerSettings: [
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("IOKit")
            ]
        ),
        .testTarget(
            name: "KeelCoreTests",
            dependencies: ["KeelCore"]
        ),
        .testTarget(
            name: "KeelTests",
            dependencies: ["Keel", "KeelCore"]
        )
    ]
)
