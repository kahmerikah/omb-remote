// swift-tools-version:5.9
// The assistant's trust rules: action modes, the gate, proposals and the audit log.
// Foundation only, so it builds and tests on macOS without the app or TailscaleKit.
import PackageDescription

let package = Package(
    name: "TrustKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TrustKit", targets: ["TrustKit"])],
    targets: [
        .target(name: "TrustKit"),
        .testTarget(name: "TrustKitTests", dependencies: ["TrustKit"]),
    ]
)
