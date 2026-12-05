// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "shineon",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ShineKit"),
        .testTarget(name: "ShineKitTests", dependencies: ["ShineKit"]),
        .executableTarget(name: "ShineMenu", dependencies: ["ShineKit"]),
        .executableTarget(
            name: "shined",
            dependencies: ["ShineKit"],
            exclude: ["Info.plist"],
            linkerSettings: [
                // CoreBluetooth requires NSBluetoothAlwaysUsageDescription, so embed
                // Info.plist into the bare executable.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/shined/Info.plist",
                ])
            ]
        ),
    ]
)
