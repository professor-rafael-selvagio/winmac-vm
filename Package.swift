// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WindowsForMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "WindowsForMac", targets: ["WindowsForMacApp"]),
        .library(name: "VMCore", targets: ["VMCore"]),
        .library(name: "HypervisorBridge", targets: ["HypervisorBridge"]),
        .library(name: "WindowsProvisioner", targets: ["WindowsProvisioner"]),
    ],
    targets: [
        .target(
            name: "VMCore",
            path: "Sources/VMCore"
        ),
        .target(
            name: "HypervisorBridge",
            dependencies: ["VMCore"],
            path: "Sources/HypervisorBridge"
        ),
        .target(
            name: "WindowsProvisioner",
            dependencies: ["VMCore"],
            path: "Sources/WindowsProvisioner"
        ),
        .executableTarget(
            name: "WindowsForMacApp",
            dependencies: ["VMCore", "HypervisorBridge", "WindowsProvisioner"],
            path: "Sources/WindowsForMacApp"
        ),
        .testTarget(
            name: "VMCoreTests",
            dependencies: ["VMCore"],
            path: "Tests/VMCoreTests"
        ),
        .testTarget(
            name: "HypervisorBridgeTests",
            dependencies: ["HypervisorBridge", "VMCore"],
            path: "Tests/HypervisorBridgeTests"
        ),
        .testTarget(
            name: "WindowsProvisionerTests",
            dependencies: ["WindowsProvisioner", "VMCore"],
            path: "Tests/WindowsProvisionerTests"
        ),
    ]
)
