// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftUIViewMonitor",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [
        .library(name: "SwiftUIViewMonitor", targets: ["SwiftUIViewMonitor"]),
        .library(name: "SwiftUIViewMonitorCore", targets: ["ViewerCore"]),
    ],
    dependencies: [
        // ViewMonitor 2.4.0 vendored 于本地：避免 Xcode 打开工程时联网解析卡住 Run，
        // 且上游升级不会静默改变行为；升级时替换 Vendor/ViewMonitor 并检查 ViewerBridge。
        .package(path: "Vendor/ViewMonitor")
    ],
    targets: [
        // 纯 Swift 领域层：无 UIKit / ViewMonitor 依赖，可在 macOS 上独立测试。
        .target(
            name: "ViewerCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // 唯一允许 import ViewMonitor 的层，隔离上游 API 与运行时变化。
        .target(
            name: "ViewerBridge",
            dependencies: [
                "ViewerCore",
                .product(name: "ViewMonitor", package: "ViewMonitor", condition: .when(platforms: [.iOS]))
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // 展示层：只依赖 Core 与系统 UI 框架，不感知 ViewMonitor。
        .target(
            name: "ViewerUI",
            dependencies: ["ViewerCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // 对外门面：组合 Bridge / UI，对外提供稳定的启动与状态 API。
        .target(
            name: "SwiftUIViewMonitor",
            dependencies: ["ViewerCore", "ViewerBridge", "ViewerUI"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ViewerCoreTests",
            dependencies: ["ViewerCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ViewerBridgeTests",
            dependencies: ["ViewerCore", "ViewerBridge", "SwiftUIViewMonitor"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
