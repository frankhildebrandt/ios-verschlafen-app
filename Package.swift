// swift-tools-version: 6.0
import PackageDescription

// The same sources are compiled directly into the iPhone app by Xcode.
let package = Package(
    name: "Weckkern",
    platforms: [.macOS(.v14), .iOS("26.0")],
    targets: [
        .target(name: "Weckkern", path: "Verschlafen/Core"),
        .testTarget(name: "WeckkernTests", dependencies: ["Weckkern"], path: "Tests")
    ]
)
