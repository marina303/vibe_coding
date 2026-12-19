// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LedgerCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "LedgerCore", targets: ["LedgerCore"])],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "LedgerCore", dependencies: ["CSQLite"]),
        .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"])
    ]
)
