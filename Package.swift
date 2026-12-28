// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "GigaDictaphone",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "GigaDictaphone", targets: ["Recorder"])],
    targets: [.executableTarget(name: "Recorder", path: "Sources/Recorder")]
)
