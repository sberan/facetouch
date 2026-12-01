// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FaceTouch",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "FaceTouch", targets: ["FaceTouch"])],
    targets: [
        .target(name: "FocusLockCore"),
        .target(name: "FocusLockUI", dependencies: ["FocusLockCore"]),
        .executableTarget(name: "FocusLockService", dependencies: ["FocusLockCore"]),
        .executableTarget(
            name: "FaceTouch",
            dependencies: ["FocusLockUI"],
            path: "Sources",
            exclude: ["Info.plist", "FaceTouch.entitlements", "AppIcon.icns", "FocusLockCore", "FocusLockUI", "FocusLockService"]
        ),
        .testTarget(name: "FocusLockTests", dependencies: ["FocusLockCore"])
    ]
)
