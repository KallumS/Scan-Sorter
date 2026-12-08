// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ScanSorter",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ScanSorter", targets: ["ScanSorter"]),
        .library(name: "ScanSorterCore", targets: ["ScanSorterCore"]),
    ],
    targets: [
        .target(name: "ScanSorterCore"),
        .executableTarget(name: "ScanSorter", dependencies: ["ScanSorterCore"]),
        .testTarget(name: "ScanSorterCoreTests", dependencies: ["ScanSorterCore"]),
    ]
)
