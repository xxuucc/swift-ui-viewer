# SwiftUIViewMonitor

基于 [daisuke0131/ViewMonitor](https://github.com/daisuke0131/ViewMonitor) 封装的 iOS Debug UI 工具库。
保留 ViewMonitor 的「开启调试 → 点击选择元素 → 当前红色 / 上一次蓝色 → 上一次元素偏移」交互，并扩展 **A/B 双槽位信息回显** 与 **带符号相对偏移**。

## 为什么选 ViewMonitor 作为底座

调研对比后，ViewMonitor 2.4.0 是当前最契合的基座：

- 同时支持 UIKit 与 SwiftUI（SwiftUI 通过 accessibility 元素检测，DEBUG 下可自动激活）；
- 点击选择元素、当前红色描边 / 上一次蓝色描边、上一次元素的间距/重叠/内边距开箱即用；
- 测量模式下屏蔽应用触摸，避免误触跳转；
- MIT 许可、Swift 6 / iOS 15+、SPM + CocoaPods 双分发。

本库不修改 ViewMonitor 源码，将 **2.4.0 vendored 于 `Vendor/ViewMonitor`** 并以 SPM 本地 path 依赖引入（离线可解析，避免 Xcode 打开工程时联网解析卡住 Run），所有对上游的依赖都集中在 `ViewerBridge` 一层。

## 分层与依赖方向

```
SwiftUIViewMonitor (对外门面: start/stop/setActiveSlot/modifier)
        │
        ├── ViewerUI       (A/B 开关、两个同构信息列表、相对信息区、穿透窗口)
        │       └── ViewerCore
        │
        └── ViewerBridge   ★ 唯一 import ViewMonitor 的层
                ├── ViewMonitorAdapter / ViewMonitorBridge  (生命周期 + 降级决策)
                ├── ViewMonitorSelectionHook                (runtime hook 捕获选择事件)
                ├── ElementScanner                          (UIKit + SwiftUI AX → ElementSnapshot)
                └── BuiltInSelectionSource                  (hook 失效时的内置选择源)
                        └── ViewerCore

ViewerCore (纯 Swift 领域层: ElementSnapshot / SelectionState / SignedOffsetCalculator / ElementInfoFormatter)
```

依赖规则：

- **只有 `ViewerBridge` 可以 `import ViewMonitor`**；Core / UI / Facade 对上游零感知。
- Core 不依赖 UIKit，可在 macOS 上独立运行单元测试。
- UI 面板挂在独立穿透窗口上，不会被 ViewMonitor 的盾视图覆盖，也不会挡住 ViewMonitor 的按钮。

### 桥接原理与版本升级维护

ViewMonitor 2.4.0 的 `MonitorOverlay` 通过 `@objc func select(sender: MonitorButton)`（ObjC selector 为 `selectWithSender:`）处理选择。`ViewMonitorSelectionHook` 在它完成红蓝描边后读取被点击按钮的 frame，再由 `ElementScanner` 映射为本库稳定的 `ElementSnapshot`，通过 `SelectionSource` / `SelectionEvent` 协议送给上层。

当上游升级后：

1. 整体替换 `Vendor/ViewMonitor` 目录（保持目标版本 `Package.swift` 可编译）；
2. 只检查/调整 `Sources/ViewerBridge/`（selector 名、UI 的 `accessibilityIdentifier`、启动接口）；
3. 若 hook 入口不存在，桥接层会自动降级到内置选择源 `BuiltInSelectionSource`，保证 A/B 面板与相对偏移仍可用，上层代码无需改动。

## 交互与 A/B 语义

1. 开启 debug 模式后，点击右上角 ViewMonitor 执行按钮进入测量模式（保留红蓝切换与上一次元素偏移）。
2. 面板顶部是 **A/B 开关，默认 A**。点击元素时，当前开关指向哪个槽位，该元素的完整信息就回显到对应列表。
3. 两个信息列表结构完全一致（每一行固定对齐，缺失字段显示 `None`）：
   `class / x / y / width / height / background / alpha / cornerRadius / text / font / fontSize / fontColor`。
4. **A 与 B 都有元素时**，面板底部显示两者的相对信息：

| 字段 | 含义 |
| --- | --- |
| `offset-origin-x` | 起始点 x 差值，默认 `B.origin.x - A.origin.x` |
| `offset-origin-y` | 起始点 y 差值，默认 `B.origin.y - A.origin.y` |
| `offset-x` | 外框水平距离：分离为正（间距），重叠为负（重叠宽度，带负号），相接为 0 |
| `offset-y` | 外框纵向距离：分离为正（间距），重叠为负（重叠高度，带负号），相接为 0 |

`offset-x` / `offset-y` 沿用 ViewMonitor `RectRelation.between` 的公式：

```
offsetX = max(A.minX, B.minX) - min(A.maxX, B.maxX)
offsetY = max(A.minY, B.minY) - min(A.maxY, B.maxY)
```

示例：`A = (20, 100, 100×40)`，`B = (150, 100, 80×40)` →
`offset-origin-x = 130`、`offset-origin-y = 0`、`offset-x = 30`（水平间距 30）、`offset-y = -40`（纵向完全重叠 40，取负）。

起点差值方向可通过 `SwiftUIViewMonitorConfiguration.direction` 切换为 `.aRelativeToB`；外框距离是对称量，不受方向影响。数值保留 1 位小数，整数省略 `.0`。

## 接入

SwiftUI：

```swift
import SwiftUIViewMonitor

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView().swiftUIViewMonitor()
        }
    }
}
```

UIKit：

```swift
import SwiftUIViewMonitor

// App 有 window 之后（如 SceneDelegate.scene(willConnectTo:)）
SwiftUIViewMonitor.start()
```

配置与运行时控制：

```swift
var config = SwiftUIViewMonitorConfiguration()
config.hidesUpstreamInfoPanel = true   // 隐藏 ViewMonitor 自带单列表（默认 true）
config.source = .viewMonitorWithFallback
config.direction = .bRelativeToA
SwiftUIViewMonitor.start(config)

SwiftUIViewMonitor.setActiveSlot(.b)   // 切换回显目标，默认 .a
SwiftUIViewMonitor.clear(.a)           // 清空单个槽位
SwiftUIViewMonitor.reset()             // 清空两槽并恢复默认 A
SwiftUIViewMonitor.stop()
```

发布构建可仅用 `#if DEBUG` 包裹启动调用。

## 验证

```bash
# macOS：运行纯领域层单元测试（13 项）
swift test --disable-sandbox

# iOS 模拟器：编译完整包 + 运行桥接契约与端到端测试（18 项）
xcodebuild test -scheme SwiftUIViewMonitor-Package \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -disableAutomaticPackageResolution
```

> ViewMonitor 2.4.0 源码随本仓库 vendored，无需联网解析 SPM 依赖。
