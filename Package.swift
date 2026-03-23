// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AddToReminders",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "AddToRemindersLib",
            path: "Sources/AddToRemindersLib"
        ),
        .executableTarget(
            name: "AddToReminders",
            dependencies: ["AddToRemindersLib"],
            path: "Sources/AddToReminders"
        ),
        .testTarget(
            name: "AddToRemindersTests",
            dependencies: ["AddToRemindersLib"],
            path: "Tests/AddToRemindersTests"
        ),
    ]
)
