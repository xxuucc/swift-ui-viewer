# SwiftUIViewMonitor

基于 [daisuke0131/ViewMonitor](https://github.com/daisuke0131/ViewMonitor) 封装的 iOS Debug UI 工具库。
在 ViewMonitor 的「开启调试 → 点击选择元素 → 屏蔽误触」交互之上，扩展 **A/B 双槽位信息回显**、**带符号相对偏移**、**固定 A 红 / B 蓝描边** 与 **视图链**。

## 为什么选 ViewMonitor 作为底座

- 同时支持 UIKit 与 SwiftUI（SwiftUI 通过 accessibility 元素检测，DEBUG 下可自动激活）；
- 点击选择元素、测量模式下屏蔽应用触摸，避免误触跳转；
- MIT 许可、Swift 6 / iOS 15+、SPM + CocoaPods 双分发。

本库将 **2.4.0 vendored 于 `Vendor/ViewMonitor`** 并以 SPM 本地 path 依赖引入（离线可解析，避免 Xcode 打开工程时联网解析卡住 Run），所有对上游的依赖都集中在 `ViewerBridge` 一层。vendored 副本只保留两处最小扫描修复（见 [`Vendor/ViewMonitor/PATCHES.md`](Vendor/ViewMonitor/PATCHES.md)）：识别 fullScreenCover 的嵌套宿主视图、只扫描最上层页面；其余上游源码未改动。

## 分层与依赖方向

```
SwiftUIViewMonitor (对外门面: start/stop/setActiveSlot/clear/reset/视图链控制/modifier)
        │
        ├── ViewerUI       (A/B 面板、A 红 B 蓝高亮框、候选框、标题行拖动、视图链浮动列表 + 确认条、穿透窗口)
        │       └── ViewerCore
        │
        └── ViewerBridge   ★ 唯一 import ViewMonitor 的层
                ├── ViewMonitorBridge / ViewMonitorSelectionHook  (生命周期 + hook + 降级决策)
                ├── ElementScanner                                (UIKit + SwiftUI AX → ElementSnapshot)
                ├── ViewChainBuilder                              (UIKit superview 链 + SwiftUI 类型层级)
                └── BuiltInSelectionSource                        (hook 失效时的内置选择源)
                        └── ViewerCore

ViewerCore (纯 Swift 领域层: ElementSnapshot / SelectionState / SignedOffsetCalculator /
            ElementInfoFormatter / ViewChainNode / SwiftUI 视图类型树解析)
```

依赖规则：

- **只有 `ViewerBridge` 可以 `import ViewMonitor`**；Core / UI / Facade 对上游零感知。
- Core 不依赖 UIKit，可在 macOS 上独立运行单元测试。
- 面板、高亮框与视图链挂在独立穿透窗口（`windowLevel = app+1`）上：不会被 ViewMonitor 盾视图覆盖，也不遮挡选择按钮。

### 桥接原理与版本升级维护

`ViewMonitorSelectionHook` 在运行时挂接两个上游入口（均为 ObjC selector）：

| 入口 | 用途 |
| --- | --- |
| `MonitorOverlay.selectWithSender:` | 元素被点击：读取按钮 frame → `ElementScanner` 映射为 `ElementSnapshot`；每次点击都视为选中（覆盖上游「再点取消」的 toggle 语义），并清除上游自带的红蓝切换描边 |
| `MonitorLauncherButton.toggle` | 右上角执行按钮切换测量模式：通知面板显隐（A/B 信息框只在开关开启后出现） |

当上游升级后：

1. 整体替换 `Vendor/ViewMonitor` 目录（保持 `Package.swift` 可编译）；
2. 检查 `Vendor/ViewMonitor/PATCHES.md` 中的两处修复是否已包含在新版本中，否则重新应用；
3. 只检查/调整 `Sources/ViewerBridge/`（selector 名、UI 的 `accessibilityIdentifier`、启动接口）；
4. 若选择入口失效，桥接层自动降级到 `BuiltInSelectionSource`；若仅开关入口失效，面板退化为常显。上层代码无需改动。

## 交互说明

1. **开关与面板显隐**：调用 `start` / `.swiftUIViewMonitor()` 后只出现右上角 ViewMonitor 执行按钮；点击它开启测量模式后，A/B 信息框才出现；再次点击关闭时面板与高亮框一起隐藏（关闭期间完全不拦截触摸）。
2. **可选区域始终是当前页面**：`fullScreenCover` / `sheet` / `alert` 等提示时，只扫描最上层页面（`presentedViewController` 链末端）的 UIKit 视图与 SwiftUI accessibility 元素。被盖住的下层页面即使仍留在窗口层级里、仍暴露旧 frame 的 accessibility 元素，也不会再生成测量按钮或出现在视图链中；关闭提示页后自动恢复为下层页面可选。
3. **A/B 开关**：面板顶部 A/B 开关默认 A，按钮热区已放大（A/B 38×32、重置 46×32）。点击元素时，当前开关指向哪个槽位，元素信息就回显到对应列表。
4. **标题行拖动**：标题整行可直接拖动（无需长按）移动面板，方便把面板挪开去点选它下方的元素；拖动与 ViewMonitor 开关状态无关（面板显示的任意状态，包括降级模式，都可拖动）。
5. **A 红 / B 蓝描边**：A 槽元素固定红色框，B 槽元素固定蓝色框，不再随「当前/上一次」切换颜色；选中新元素只替换对应槽位的描边。高亮框由本库绘制（不拦截触摸），并清除 ViewMonitor 自带的红蓝切换描边。
6. **重置**：A、B 两个槽位同时清空并恢复默认开关 A，同时清除 ViewMonitor 自身的按钮选中态与描边，回到「未选中任何视图元素」的状态（测量模式保持开启，可继续点选）。
7. **信息列表**：两个列表结构完全一致（缺失字段显示 `None`）：
   `class / x / y / width / height / background / alpha / cornerRadius / text / font / fontSize / fontColor`。
8. **相对信息**（A 与 B 都有元素时）：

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

起点差值方向可通过 `SwiftUIViewMonitorConfiguration.direction` 切换为 `.aRelativeToB`；外框距离是对称量，不受方向影响。数值保留 1 位小数，整数省略 `.0`。

### 信息面板永远只做回显

信息面板、高亮框与视图链都挂在独立穿透窗口上（`canBecomeKey = false`，并统一打上 ViewMonitor 约定的 `rejectedTag = 5292739`，同时 hiding accessibility）。因此：

- 点击面板按钮（如重置）不会让覆盖窗口成为 keyWindow，ViewMonitor 后续 reload 仍只扫描应用窗口；
- 即使上游误扫覆盖窗口，也会整棵跳过调试 UI；
- 面板内的文字、按钮不会变成可选目标，可选区域始终是页面元素。

## 视图链

面板最后一行是「显示视图链」按钮（无选中元素时置灰）。点击后在面板旁弹出可滚动的视图链列表：

列表以**当前选中元素**为中心，默认滚动定位到当前行（`当前` 标记 + 黄色高亮），向上是它的父节点一直到根视图，向下是它下一层包含的直接子元素：

- **UIKit**：向上沿 superview 回溯（跳过系统过渡容器），向下展开直接子视图（过滤隐藏 / 零尺寸 / 系统内部容器）；自定义 UIView 子类显示类名，系统类显示类型名（如 `UILabel`、`UIButton`、`UIView`）。
- **SwiftUI**：解析 `_UIHostingView` 运行时类型名中的泛型参数，还原静态层级后按 accessibility 元素配对，显示 `VStack`、`HStack`、`Text`、`Button` 等类型名，并可展开容器节点的直接子节点；用户自定义 View struct 显示 struct 名（加粗 + 青色图标），其 `body` 内部层级系统不公开，此时以「根视图名 → 选中元素」回退，确认根视图节点后向下用 accessibility 元素近似其直接子元素。
- 每行显示节点名与尺寸。**点击节点**不会立刻切换：先用橙色候选框框选该元素区域，并在列表内弹出「是否选中 XXX？」确认条（取消 / 确认）；**确认**后该节点成为新的当前元素（回显到当前 A/B 槽位、更新 A 红 / B 蓝框与相对信息），视图链以新节点为中心重建并重新定位；**取消**保持原选中元素。
- **点击列表外任意区域**（包括面板、应用界面、执行按钮）即收起列表并清除候选框。
- 视图链以「最近一次选中的元素」为中心：切换 A/B 开关不会改变它。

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
SwiftUIViewMonitor.reset()             // 清空 A/B、恢复默认 A 并清除上游选中态
SwiftUIViewMonitor.showViewChain()     // 展开 / 收起 / 切换视图链（与点击面板按钮等价）
SwiftUIViewMonitor.hideViewChain()
SwiftUIViewMonitor.toggleViewChain()
SwiftUIViewMonitor.stop()
```

发布构建可仅用 `#if DEBUG` 包裹启动调用。

## 验证

```bash
# macOS：运行纯领域层单元测试（21 项）
swift test --disable-sandbox

# iOS 模拟器：编译完整包 + 运行桥接契约、视图链与端到端测试（12 项）
xcodebuild test -scheme SwiftUIViewMonitor-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -disableAutomaticPackageResolution
```

> ViewMonitor 2.4.0 源码随本仓库 vendored，无需联网解析 SPM 依赖。
