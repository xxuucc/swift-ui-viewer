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
        // 精确锁定版本：上游升级不会静默改变行为；升级时只需检查/调整 ViewerBridge。
        .package(url: "https://github.com/daisuke0131/ViewMonitor.git", exact: "2.4.0")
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
