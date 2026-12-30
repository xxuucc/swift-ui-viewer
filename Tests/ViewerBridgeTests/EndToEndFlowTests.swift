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

    @Test("视图链：默认定位当前元素，点选节点先框选确认，确认后成为新节点")
    func viewChainCentersSelectedNodeAndConfirms() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let card = UIView(frame: CGRect(x: 20, y: 80, width: 200, height: 120))
        let label = UILabel(frame: CGRect(x: 10, y: 20, width: 100, height: 30))
        label.text = "First"
        let badge = UILabel(frame: CGRect(x: 10, y: 70, width: 40, height: 20))
        badge.text = "B"
        card.addSubview(label)
        card.addSubview(badge)
        window.addSubview(card)

        ViewMonitorBridge.setTestingKeyWindow(window)
        defer { ViewMonitorBridge.setTestingKeyWindow(nil) }

        let model = ViewerPanelModel()
        let bridge = ViewMonitorBridge(preference: .builtIn, hidesUpstreamInfoPanel: true)
        var activities: [Bool] = []
        bridge.activityHandler = { activities.append($0) }
        bridge.start(sink: model)
        model.chainProvider = { [weak bridge] snapshot in bridge?.viewChain(for: snapshot) ?? [] }
        model.chainNodeProvider = { [weak bridge] node in bridge?.viewChain(around: node) ?? [] }
        defer { bridge.stop() }

        // 降级选择源启动即进入可测量状态，面板应显示。
        #expect(activities == [true])
        #expect(model.canShowChain == false)
        model.showChain()
        #expect(model.chainVisible == false)

        let buttons = descendants(of: window, identifier: "SwiftUIViewMonitor.selectionButton")
            .compactMap { $0 as? UIButton }
        #expect(buttons.count == 2)
        let firstButton = try #require(buttons.first { $0.frame == CGRect(x: 30, y: 100, width: 100, height: 30) })
        tap(firstButton)
        #expect(model.state.latestSlot == .a)
        #expect(model.canShowChain == true)

        model.showChain()
        #expect(model.chainVisible == true)
        // 当前元素为 UILabel「First」：祖先 UIView → UILabel，默认定位到当前行。
        #expect(model.chainNodes.map(\.title) == ["UIView", "UILabel"])
        #expect(model.chainNodes.map(\.isSelectedElement) == [false, true])
        #expect(model.chainSelectedIndex == 1)

        // 点击祖先 UIView：先进入待确认并框选，不立即改变选中元素。
        model.setActiveSlot(.b)
        let containerNode = try #require(model.chainNodes.first)
        model.requestChainSelection(containerNode)
        #expect(model.pendingChainSelection?.id == containerNode.id)
        #expect(model.chainVisible == true)
        #expect(model.state.slotB == nil)
        #expect(model.state.latestSlot == .a)

        // 取消：保持原选中元素。
        model.cancelChainSelection()
        #expect(model.pendingChainSelection == nil)
        #expect(model.state.slotB == nil)

        // 再次点选并确认：容器成为新的当前节点，链以其为中心重建（向上根、向下直接子元素）。
        model.requestChainSelection(containerNode)
        model.confirmChainSelection()
        #expect(model.pendingChainSelection == nil)
        #expect(model.chainVisible == true)
        #expect(model.state.latestSlot == .b)
        #expect(model.state.slotB?.frame == Rect(x: 20, y: 80, width: 200, height: 120))
        #expect(model.state.latestSnapshot?.frame == Rect(x: 20, y: 80, width: 200, height: 120))
        #expect(model.chainNodes.map(\.title) == ["UIView", "UILabel", "UILabel"])
        #expect(model.chainNodes.map(\.isSelectedElement) == [true, false, false])
        #expect(model.chainNodes.map(\.depth) == [0, 1, 1])
        #expect(model.chainSelectedIndex == 0)
        #expect(model.chainNodes[1].snapshot.frame == Rect(x: 30, y: 100, width: 100, height: 30))
        #expect(model.chainNodes[2].snapshot.frame == Rect(x: 30, y: 150, width: 40, height: 20))

        let offset = try #require(model.state.relativeOffset)
        #expect(offset.offsetOriginX == -10)
        #expect(offset.offsetOriginY == -20)
        #expect(offset.offsetX == -100)
        #expect(offset.offsetY == -30)

        // 重置：A/B 都为空、恢复默认 A、视图链收起，并通知选择源清理选中态。
        model.reset()
        #expect(model.state.slotA == nil)
        #expect(model.state.slotB == nil)
        #expect(model.state.activeSlot == .a)
        #expect(model.state.latestSlot == nil)
        #expect(model.canShowChain == false)
        #expect(model.chainVisible == false)
        #expect(model.pendingChainSelection == nil)
        #expect(activities == [true])
    }
}
#endif
