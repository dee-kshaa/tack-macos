// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TackMac",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "TackMac", targets: ["TackMac"])],
    targets: [.executableTarget(name: "TackMac")]
)
