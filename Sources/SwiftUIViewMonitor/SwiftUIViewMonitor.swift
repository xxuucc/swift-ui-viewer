#if canImport(UIKit)
import Foundation
import UIKit
import ViewerCore
import ViewerBridge
import ViewerUI

/// Debug UI 工具库对外门面。
///
/// 典型用法（SwiftUI）：
/// ```swift
/// ContentView().swiftUIViewMonitor()
/// ```
/// 典型用法（UIKit）：
/// ```swift
/// SwiftUIViewMonitor.start()
/// ```
/// 开启后点击任意元素，信息会回显到当前 A/B 开关对应的列表（默认 A）；
/// 将开关切到 B 再点击另一个元素，两个列表都有值时自动显示相对信息。
@MainActor
public final class SwiftUIViewMonitor {
    static let shared = SwiftUIViewMonitor()

    private var model: ViewerPanelModel
    private var configuration: SwiftUIViewMonitorConfiguration = .default
    private var bridge: (any SelectionSource)?
    private var panelHost: ViewerPanelHost?
    private var started = false
    private var observingOrientation = false

    private init() {
        self.model = ViewerPanelModel()
    }

    // MARK: - Public API

    public static func start(_ configuration: SwiftUIViewMonitorConfiguration = .default) {
        shared.start(configuration)
    }

    public static func stop() {
        shared.stop()
    }

    /// 在 DEBUG 构建下激活 SwiftUI accessibility 树，使 SwiftUI 元素可被检测。
    @discardableResult
    public static func enableSwiftUIElementDetection() -> Bool {
        ViewMonitorBridge.enableSwiftUIElementDetection()
    }

    /// 切换点击元素回显的目标列表，默认 A。
    public static func setActiveSlot(_ slot: Slot) {
        shared.model.setActiveSlot(slot)
    }

    public static func clear(_ slot: Slot) {
        shared.model.clear(slot)
    }

    public static func reset() {
        shared.model.reset()
    }

    /// 展开最新选中元素的视图链列表（与点击面板底部「显示视图链」等价）。
    public static func showViewChain() {
        shared.model.showChain()
    }

    public static func hideViewChain() {
        shared.model.hideChain()
    }

    public static func toggleViewChain() {
        shared.model.toggleChain()
    }

    /// 当前 A/B 槽位与相对信息，可用于测试或自定义 UI。
    public static var state: SelectionState {
        shared.model.state
    }

    public static var isStarted: Bool {
        shared.started
    }

    /// 测试注入点：单元测试宿主没有 connected scene 时可注入 keyWindow。
    public static func setTestingKeyWindow(_ window: UIWindow?) {
        ViewMonitorBridge.setTestingKeyWindow(window)
    }

    // MARK: - Implementation

    private func start(_ configuration: SwiftUIViewMonitorConfiguration) {
        guard !started, let appWindow = Self.keyWindow else { return }
        started = true
        self.configuration = configuration

        let model = ViewerPanelModel(configuration: configuration)
        self.model = model

        // 先挂面板（其 UIHostingController 的 viewDidAppear 须早于 ViewMonitor 的 swizzling），
        // 再启动桥接层，间接调用 ViewMonitor.start()。
        let host = ViewerPanelHost(model: model, panelWidth: configuration.panelWidth)
        host.show(on: appWindow)
        panelHost = host

        if configuration.enablesSwiftUIElementDetection {
            ViewMonitorBridge.enableSwiftUIElementDetection()
        }

        let bridge = ViewMonitorBridge(
            preference: configuration.source,
            hidesUpstreamInfoPanel: configuration.hidesUpstreamInfoPanel
        )
        // ViewMonitor 开关开启后才显示 A/B 信息框与红蓝高亮框。
        bridge.activityHandler = { [weak host] active in
            host?.setActive(active)
        }
        // 视图链由桥接层根据选中元素构建：向上父节点到根、向下直接子元素。
        model.chainProvider = { [weak bridge] snapshot in
            bridge?.viewChain(for: snapshot) ?? []
        }
        // 确认视图链节点后，以该节点为锚点重新居中构建。
        model.chainNodeProvider = { [weak bridge] node in
            bridge?.viewChain(around: node) ?? []
        }
        // 重置：同时清除 ViewMonitor 自身的选中态与描边。
        model.onReset = { [weak bridge] in
            bridge?.clearUpstreamSelection()
        }
        bridge.start(sink: model)
        self.bridge = bridge

        if !observingOrientation {
            observingOrientation = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(orientationChanged),
                name: UIDevice.orientationDidChangeNotification,
                object: nil
            )
        }
    }

    private func stop() {
        guard started else { return }
        if observingOrientation {
            NotificationCenter.default.removeObserver(self, name: UIDevice.orientationDidChangeNotification, object: nil)
            observingOrientation = false
        }
        bridge?.stop()
        bridge = nil
        panelHost?.hide()
        panelHost = nil
        model.reset()
        started = false
    }

    private static var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive }
        return (active ?? scenes.first)?.keyWindow
    }

    @objc private func orientationChanged() {
        // 等窗口 bounds 更新完成后再调整穿透窗口与面板位置。
        DispatchQueue.main.async { [weak self] in
            guard let self, self.started else { return }
            self.panelHost?.updateLayout()
        }
    }
}
#endif
