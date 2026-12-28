#if canImport(UIKit)
import Testing
import UIKit
import ViewerCore
@testable import ViewerBridge
import ViewerUI
@testable import SwiftUIViewMonitor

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
