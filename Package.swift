// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FaceTouch",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "FaceTouch", targets: ["FaceTouch"])],
    targets: [
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
        ),
        .target(name: "FocusLockCore"),
        .target(name: "FocusLockUI", dependencies: ["FocusLockCore"]),
        .executableTarget(name: "FocusLockService", dependencies: ["FocusLockCore"]),
        .executableTarget(
            name: "FaceTouch",
            dependencies: ["FocusLockUI", "Sparkle"],
            path: "Sources",
            exclude: ["Info.plist", "FaceTouch.entitlements", "AppIcon.icns", "FocusLockCore", "FocusLockUI", "FocusLockService"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "FocusLockTests", dependencies: ["FocusLockCore"])
    ]
)
