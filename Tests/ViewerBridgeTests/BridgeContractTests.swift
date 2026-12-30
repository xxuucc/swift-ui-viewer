#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
import ViewerCore
@testable import ViewerBridge
import ViewerUI
@testable import SwiftUIViewMonitor

private final class FakeLauncher: UIButton {
    /// 替身原实现：执行按钮切换时翻转选中态。
    @objc(swiftUIViewMonitor_hookToggle)
    func swiftUIViewMonitor_hookToggle() {
        isSelected.toggle()
    }
}

final class StubCardView: UIView {}

private final class FakeOverlay: NSObject {
    /// 替身原实现，避免构造 ViewMonitor 内部未暴露的 initializer。
    @objc(swiftUIViewMonitor_hookSelectWithSender:)
    func swiftUIViewMonitor_hookSelectWithSender(_ sender: AnyObject) {}
}

@Suite("桥接层契约（iOS）", .serialized)
@MainActor
struct BridgeContractTests {
    @Test("ViewMonitor 2.4.0 的选择入口可被桥接层识别")
    func hookEntryIsAvailable() {
        #expect(ViewMonitorSelectionHook.isAvailable())
        #expect(ViewMonitorSelectionHook.install())
    }

    @Test("hook 替换选择入口 IMP 并把选择事件转发给桥接回调")
    func hookForwardsSelection() throws {
        #expect(ViewMonitorSelectionHook.install())
        guard let overlayClass = NSClassFromString("ViewMonitor.MonitorOverlay"),
              let buttonClass = NSClassFromString("ViewMonitor.MonitorButton") as? UIButton.Type,
              let originalMethod = class_getInstanceMethod(overlayClass, Selector(("selectWithSender:"))),
              let hookMethod = class_getInstanceMethod(overlayClass, Selector(("swiftUIViewMonitor_hookSelectWithSender:")))
        else {
            Issue.record("找不到 ViewMonitor 内部类型，桥接层应走降级路径")
            return
        }
        // 交换后 selectWithSender: 指向桥接代理 IMP，hookSelector 指向原实现。
        #expect(method_getImplementation(originalMethod) != method_getImplementation(hookMethod))
        let proxyIMP = method_getImplementation(originalMethod)

        let hookSelector = Selector(("swiftUIViewMonitor_hookSelectWithSender:"))
        let fake = FakeOverlay()
        let button = buttonClass.init(frame: CGRect(x: 10, y: 20, width: 60, height: 30))
        button.isSelected = true
        var received: UIView?
        var receivedSelected = false
        ViewMonitorSelectionHook.handler = { view, selected in
            received = view
            receivedSelected = selected
        }
        defer { ViewMonitorSelectionHook.handler = nil }

        let invoke = unsafeBitCast(proxyIMP, to: (@convention(c) (AnyObject, Selector, AnyObject) -> Void).self)
        invoke(fake, hookSelector, button)

        #expect(received === button)
        #expect(receivedSelected)
    }

    @Test("hook 捕获执行按钮开关切换并通知面板显隐")
    func launcherHookForwardsActivity() throws {
        #expect(ViewMonitorSelectionHook.installLauncherHook())
        guard let launcherClass = NSClassFromString("ViewMonitor.MonitorLauncherButton"),
              let originalMethod = class_getInstanceMethod(launcherClass, Selector(("toggle"))),
              let hookMethod = class_getInstanceMethod(launcherClass, Selector(("swiftUIViewMonitor_hookToggle")))
        else {
            Issue.record("找不到 ViewMonitor 执行按钮入口")
            return
        }
        #expect(method_getImplementation(originalMethod) != method_getImplementation(hookMethod))
        let proxyIMP = method_getImplementation(originalMethod)
        let invoke = unsafeBitCast(proxyIMP, to: (@convention(c) (AnyObject, Selector) -> Void).self)

        var activities: [Bool] = []
        ViewMonitorSelectionHook.activityHandler = { activities.append($0) }
        defer { ViewMonitorSelectionHook.activityHandler = nil }

        let fake = FakeLauncher(frame: CGRect(x: 0, y: 0, width: 72, height: 49))
        invoke(fake, Selector(("swiftUIViewMonitor_hookToggle")))
        invoke(fake, Selector(("swiftUIViewMonitor_hookToggle")))
        #expect(activities == [true, false])
    }

    @Test("ViewMonitor 模式下再次点击已选元素仍视为选中，并清除上游红蓝描边")
    func bridgeAlwaysSelectsOnTap() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        ViewMonitorBridge.setTestingKeyWindow(window)
        defer { ViewMonitorBridge.setTestingKeyWindow(nil) }

        let model = ViewerPanelModel()
        let bridge = ViewMonitorBridge(preference: .viewMonitorWithFallback, hidesUpstreamInfoPanel: true)
        defer { bridge.stop() }
        bridge.start(sink: model)
        #expect(bridge.activeMode == .viewMonitor)

        guard let buttonClass = NSClassFromString("ViewMonitor.MonitorButton") as? UIButton.Type else {
            Issue.record("找不到 ViewMonitor 元素按钮类型")
            return
        }
        let button = buttonClass.init(frame: CGRect(x: 10, y: 20, width: 100, height: 30))
        button.isSelected = false
        button.layer.borderWidth = 2
        window.addSubview(button)

        // 上游已把按钮 toggle 成未选中（再次点击同一元素），桥接层仍应记录为选中。
        ViewMonitorSelectionHook.handler?(button, false)
        #expect(button.isSelected == true)
        #expect(button.layer.borderWidth == 0)
        let slotA = try #require(model.state.slotA)
        #expect(slotA.frame == Rect(x: 10, y: 20, width: 100, height: 30))

        // 连续再次点击仍能更新当前槽位，不会被取消选中吞掉。
        ViewMonitorSelectionHook.handler?(button, false)
        #expect(model.state.slotA?.frame == Rect(x: 10, y: 20, width: 100, height: 30))
    }

    @Test("视图链：UIKit 目标回溯 superview，自定义类显示类名")
    func chainBuilderUIKitHierarchy() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let card = StubCardView(frame: CGRect(x: 20, y: 80, width: 200, height: 120))
        let label = UILabel(frame: CGRect(x: 10, y: 20, width: 80, height: 20))
        label.text = "Title"
        card.addSubview(label)
        window.addSubview(card)

        let scanner = ElementScanner()
        let snapshot = try #require(scanner.snapshots(in: window).first { $0.className == "UILabel" })
        let builder = ViewChainBuilder(scanner: scanner)
        let anchor = try #require(builder.resolveAnchor(for: snapshot, in: window))
        let result = builder.build(around: anchor, in: window)
        let chain = result.nodes
        #expect(chain.map(\.title) == ["StubCardView", "UILabel"])
        #expect(chain.map(\.depth) == [0, 1])
        #expect(chain[0].isCustomNamed == true)
        #expect(chain[1].isCustomNamed == false)
        #expect(chain[0].isSelectedElement == false)
        #expect(chain[1].isSelectedElement == true)
        #expect(chain[0].snapshot.frame == Rect(x: 20, y: 80, width: 200, height: 120))
        #expect(chain[1].snapshot.frame == Rect(x: 30, y: 100, width: 80, height: 20))
        #expect(result.anchors.count == chain.count)

        // 以容器节点为锚点重新构建：自身成为当前节点，向下展开直接子视图。
        let cardAnchor = try #require(result.anchors[chain[0].id])
        let rebuilt = builder.build(around: cardAnchor, in: window).nodes
        #expect(rebuilt.map(\.title) == ["StubCardView", "UILabel"])
        #expect(rebuilt.map(\.isSelectedElement) == [true, false])
        #expect(rebuilt.map(\.depth) == [0, 1])
        #expect(rebuilt[1].snapshot.frame == Rect(x: 30, y: 100, width: 80, height: 20))
    }

    @Test("重建视图链：父节点在上、直接子元素在下，两级之外的孙元素不展开")
    func chainBuilderIncludesDirectChildrenOnly() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let root = StubCardView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let header = UIView(frame: CGRect(x: 10, y: 10, width: 280, height: 60))
        let title = UILabel(frame: CGRect(x: 5, y: 5, width: 120, height: 20))
        let nested = UIButton(frame: CGRect(x: 5, y: 30, width: 60, height: 24))
        header.addSubview(title)
        header.addSubview(nested)
        let footer = UILabel(frame: CGRect(x: 10, y: 200, width: 100, height: 20))
        root.addSubview(header)
        root.addSubview(footer)
        window.addSubview(root)

        let scanner = ElementScanner()
        let titleSnapshot = try #require(scanner.snapshots(in: window).first { $0.className == "UILabel" && $0.frame == Rect(x: 15, y: 15, width: 120, height: 20) })
        let builder = ViewChainBuilder(scanner: scanner)
        let anchor = try #require(builder.resolveAnchor(for: titleSnapshot, in: window))
        let first = builder.build(around: anchor, in: window)
        #expect(first.nodes.map(\.title) == ["StubCardView", "UIView", "UILabel"])
        #expect(first.nodes.last?.isSelectedElement == true)

        // 以中间容器节点为锚点重新构建：上方保留祖先，下方只展开直接子视图。
        let headerNode = first.nodes[1]
        let headerAnchor = try #require(first.anchors[headerNode.id])
        let nodes = builder.build(around: headerAnchor, in: window).nodes
        #expect(nodes.map(\.title) == ["StubCardView", "UIView", "UILabel", "UIButton"])
        #expect(nodes.map(\.depth) == [0, 1, 2, 2])
        #expect(nodes.map(\.isSelectedElement) == [false, true, false, false])
        // 直接子视图的 frame 使用各自真实位置。
        #expect(nodes[2].snapshot.frame == Rect(x: 15, y: 15, width: 120, height: 20))
        #expect(nodes[3].snapshot.frame == Rect(x: 15, y: 40, width: 60, height: 24))
    }

    @Test("重置清除上游 MonitorButton 的选中态与描边")
    func clearUpstreamSelectionResetsButtons() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        ViewMonitorBridge.setTestingKeyWindow(window)
        defer { ViewMonitorBridge.setTestingKeyWindow(nil) }

        let model = ViewerPanelModel()
        let bridge = ViewMonitorBridge(preference: .viewMonitorWithFallback, hidesUpstreamInfoPanel: true)
        bridge.start(sink: model)
        defer { bridge.stop() }

        guard let buttonClass = NSClassFromString("ViewMonitor.MonitorButton") as? UIButton.Type else {
            Issue.record("找不到 ViewMonitor 元素按钮类型")
            return
        }
        let button = buttonClass.init(frame: CGRect(x: 10, y: 20, width: 100, height: 30))
        button.isSelected = true
        button.layer.borderWidth = 2
        button.layer.borderColor = UIColor.red.cgColor
        window.addSubview(button)

        bridge.clearUpstreamSelection()
        #expect(button.isSelected == false)
        #expect(button.layer.borderWidth == 0)
        #expect(button.layer.borderColor == nil)
    }

    @Test("信息面板所在覆盖窗口被标记拒绝，扫描器与桥接层都不会选中它")
    func overlayWindowIsRejected() {
        let overlay = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        overlay.tag = ViewerOverlayTag.upstreamRejected
        let label = UILabel(frame: CGRect(x: 10, y: 10, width: 100, height: 20))
        overlay.addSubview(label)
        #expect(ElementScanner().snapshots(in: overlay).isEmpty)
        #expect(WindowResolver.isDebugOverlay(overlay))
    }

    @Test("ElementScanner 提取 UIKit 视图的窗口坐标与属性")
    func scannerExtractsUIView() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let container = UIView(frame: CGRect(x: 20, y: 50, width: 200, height: 100))
        let label = UILabel(frame: CGRect(x: 10, y: 10, width: 80, height: 20))
        label.text = "Title"
        label.backgroundColor = .black
        label.layer.cornerRadius = 4
        container.addSubview(label)
        window.addSubview(container)

        let snapshots = ElementScanner().snapshots(in: window)
        let found = try #require(snapshots.first { $0.className == "UILabel" })
        #expect(found.frame == Rect(x: 30, y: 60, width: 80, height: 20))
        #expect(found.backgroundColorHex == "000000")
        #expect(found.cornerRadius == 4)
        #expect(found.alpha == 1)
    }

    @Test("宿主视图识别与类型名解析")
    func hostingViewDetection() {
        let hosting = UIHostingController(rootView: Text("Hello"))
        #expect(ElementScanner.isHostingView(hosting.view))
        #expect(ElementScanner.hostingTypeName(of: hosting.view).contains("_UIHostingView<"))
        #expect(!ElementScanner.isHostingView(UIView()))
    }

    @Test("fullScreenCover 盖住下层页面时，扫描器只返回最上层页面的元素")
    func scannerOnlyScansTopmostPresentedPage() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        // 被 fullScreenCover 盖住的下层页面：视图仍留在 window 层级中。
        let coveredPage = UIView(frame: window.bounds)
        let coveredLabel = UILabel(frame: CGRect(x: 20, y: 100, width: 100, height: 20))
        coveredLabel.text = "Covered"
        coveredPage.addSubview(coveredLabel)
        window.addSubview(coveredPage)
        // 最上层页面：与下层页面是各自独立的提示容器。
        let coverPage = UIView(frame: window.bounds)
        let coverLabel = UILabel(frame: CGRect(x: 20, y: 200, width: 100, height: 20))
        coverLabel.text = "Cover"
        coverPage.addSubview(coverLabel)
        window.addSubview(coverPage)

        let scanner = ElementScanner()
        let coverFrame = Rect(x: 20, y: 200, width: 100, height: 20)
        let coveredFrame = Rect(x: 20, y: 100, width: 100, height: 20)

        let filtered = scanner.snapshots(in: window, activePage: coverPage)
        #expect(filtered.contains { $0.frame == coverFrame })
        #expect(!filtered.contains { $0.frame == coveredFrame })

        // 不过滤时两层页面的元素都能扫到（保持原有行为）。
        let all = scanner.snapshots(in: window, activePage: nil)
        #expect(all.contains { $0.frame == coverFrame })
        #expect(all.contains { $0.frame == coveredFrame })
    }

    @Test("面板模型按当前开关把事件分发到 A/B 槽位")
    func panelModelRoutesEvents() throws {
        let configuration = SwiftUIViewMonitorConfiguration()
        let model = ViewerPanelModel(configuration: configuration)

        let a = ElementSnapshot(className: "UILabel", frame: Rect(x: 0, y: 0, width: 100, height: 40))
        let b = ElementSnapshot(className: "UIButton", frame: Rect(x: 120, y: 0, width: 60, height: 40))
        model.receive(SelectionEvent(snapshot: a))
        model.setActiveSlot(.b)
        model.receive(SelectionEvent(snapshot: b))

        #expect(model.state.activeSlot == .b)
        #expect(model.state.slotA?.className == "UILabel")
        #expect(model.state.slotB?.className == "UIButton")
        let offset = try #require(model.state.relativeOffset)
        #expect(offset.offsetOriginX == 120)
        #expect(offset.offsetX == 20)
        #expect(offset.offsetY == -40)
    }
}
#endif
