# 本地补丁说明（SwiftUIViewMonitor 维护）

`Vendor/ViewMonitor` 基于上游 **ViewMonitor 2.4.0**（MIT）。为修复真实设备/新版 iOS 上的两个
扫描缺陷，本库在 vendored 副本上做了最小改动；升级上游时请对照本文件检查或重新应用。

## 1. 识别 fullScreenCover 的嵌套宿主视图

- 文件：`Sources/ViewMonitor/Core/ViewHierarchyScanner.swift`
- 位置：`isDefaultHostingView(_:)`
- 现象：iOS 26+ 的 SwiftUI `fullScreenCover` 用 `_UIHostingView` 的嵌套子类
  （`PresentationHostingController<AnyView>.HostingView`）承载内容，`String(describing:)`
  只剩 `"HostingView"`，原来的前缀判断返回 false，导致当前页面的 SwiftUI 元素完全检测不到。
- 修复：沿 `class_getSuperclass` 链查找类名包含 `_UIHostingView` 的父类。

## 2. 只扫描最上层页面（排除被遮挡页面的旧元素）

- 文件：`Sources/ViewMonitor/Core/ViewHierarchyScanner.swift`
- 位置：`activePageView(in:)`、`isOnActivePage(_:activePage:)`、`measurementTargets(in:)`、
  `collectTargets(...)`、`hasHostingView(in:)`
- 现象：`fullScreenCover` / `sheet` / `alert` 提示时，被盖住的页面视图仍留在 window 层级中，
  其 accessibility 元素以**旧 frame**继续暴露。上游只对 UIKit 视图做了 hidden/alpha 判断，
  对 accessibility 元素没有任何可见性判断，于是被盖住页面的元素会在当前页面上生成
  “幽灵”测量按钮（绿色高亮框位置错乱、点出来是上一页的内容）。
- 修复：以 `window.rootViewController` 的 `presentedViewController` 链末端视图作为当前页面，
  只收集其子树内的 UIKit 视图与 accessibility 元素。`rootViewController == nil` 时不过滤。

对应地，本库自己的 `ViewerBridge/ElementScanner.swift` 与 `ViewChainBuilder.swift` 采用同样的
宿主视图识别与最上层页面过滤，保证快照映射、视图链与可选按钮一致。
