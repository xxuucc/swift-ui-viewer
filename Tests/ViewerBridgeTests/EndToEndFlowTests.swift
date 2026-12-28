#if canImport(UIKit)
import Testing
import UIKit
import ViewerCore
@testable import ViewerBridge
import ViewerUI

@Suite("端到端选择链路（iOS）", .serialized)
@MainActor
struct EndToEndFlowTests {
    private func descendants(of view: UIView, identifier: String) -> [UIView] {
        var result: [UIView] = []
        for subview in view.subviews {
            if subview.accessibilityIdentifier == identifier { result.append(subview) }
            result.append(contentsOf: descendants(of: subview, identifier: identifier))
        }
        return result
    }

    /// SPM 单元测试宿主没有 UIApplicationMain，UIControl.sendActions 无法派发，
    /// 因此直接调用按钮注册的 target-action，验证同一条回调链路。
    private func tap(_ button: UIButton) {
        guard let target = button.allTargets.first as? NSObject else {
            Issue.record("选择按钮未绑定 NSObject target")
            return
        }
        target.perform(Selector(("builtInSelectionSourceSelect:")), with: button)
    }

    @Test("降级选择源点击元素后按 A/B 开关回显并计算相对信息")
    func builtInFlowFeedsABLists() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let first = UILabel(frame: CGRect(x: 20, y: 100, width: 100, height: 40))
        first.text = "First"
        let second = UILabel(frame: CGRect(x: 150, y: 100, width: 60, height: 40))
        second.text = "Second"
        window.addSubview(first)
        window.addSubview(second)

        ViewMonitorBridge.setTestingKeyWindow(window)
        defer { ViewMonitorBridge.setTestingKeyWindow(nil) }

        let model = ViewerPanelModel()
        let bridge = ViewMonitorBridge(preference: .builtIn, hidesUpstreamInfoPanel: true)
        bridge.start(sink: model)
        defer { bridge.stop() }

        #expect(bridge.activeMode == .builtIn)
        let buttons = descendants(of: window, identifier: "SwiftUIViewMonitor.selectionButton")
            .compactMap { $0 as? UIButton }
        #expect(buttons.count == 2)

        tap(buttons[0])
        #expect(model.state.slotA?.className == "UILabel")
        #expect(model.state.slotB == nil)
        #expect(model.state.relativeOffset == nil)

        model.setActiveSlot(.b)
        tap(buttons[1])
        let a = try #require(model.state.slotA)
        let b = try #require(model.state.slotB)
        let offset = try #require(model.state.relativeOffset)
        #expect(a.frame.origin.x == 20)
        #expect(b.frame.origin.x == 150)
        #expect(offset.offsetOriginX == 130)
        #expect(offset.offsetOriginY == 0)
        #expect(offset.offsetX == 30)
        #expect(offset.offsetY == -40)
    }
}
#endif
