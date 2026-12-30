#if canImport(UIKit)
import UIKit
import ViewerCore
import ViewMonitor

/// 桥接层门面：上层只通过 SelectionSource 协议与它交互。
/// 本文件（连同 ViewMonitorSelectionHook）是整个包中唯一 import ViewMonitor 的位置。
@MainActor
public final class ViewMonitorBridge: SelectionSource {
    enum Mode {
        case none
        case viewMonitor
        case builtIn
    }

    /// 测量模式（右上角执行按钮）开/关变化时回调；面板据此决定 A/B 信息框显隐。
    public var activityHandler: ((Bool) -> Void)?

    private let preference: SelectionSourcePreference
    private let hidesUpstreamInfoPanel: Bool
    private let scanner = ElementScanner()
    private weak var sink: (any SelectionSink)?
    private weak var lastWindow: UIWindow?
    private var fallback: BuiltInSelectionSource?
    private var mode: Mode = .none
    /// 当前展示的视图链节点 → 元素锚点；确认切换节点后凭锚点重新居中构建。
    private var chainAnchors: [UUID: ViewChainBuilder.Anchor] = [:]

    public init(preference: SelectionSourcePreference, hidesUpstreamInfoPanel: Bool) {
        self.preference = preference
        self.hidesUpstreamInfoPanel = hidesUpstreamInfoPanel
    }

    /// 当前实际生效的选择源，便于诊断与测试。
    var activeMode: Mode { mode }

    /// 转发 ViewMonitor 的 SwiftUI 元素检测开关，避免上层直接依赖上游类型。
    @discardableResult
    public static func enableSwiftUIElementDetection() -> Bool {
        ViewMonitor.enableSwiftUIElementDetection()
    }

    /// 测试注入点：单元测试宿主没有 connected scene 时可注入 keyWindow。
    public static func setTestingKeyWindow(_ window: UIWindow?) {
        WindowResolver.injectedKeyWindow = window
    }

    public func start(sink: any SelectionSink) {
        guard mode == .none else { return }
        self.sink = sink
        lastWindow = WindowResolver.keyWindow

        switch preference {
        case .builtIn:
            startFallback(sink: sink)

        case .viewMonitorOnly, .viewMonitorWithFallback:
            if ViewMonitorSelectionHook.install() {
                mode = .viewMonitor
                ViewMonitorSelectionHook.handler = { [weak self] button, _ in
                    self?.handleElementTap(button)
                }
                ViewMonitorSelectionHook.activityHandler = { [weak self] active in
                    self?.activityHandler?(active)
                }
                let launcherHooked = ViewMonitorSelectionHook.installLauncherHook()
                // 复用 ViewMonitor 的启动、SwiftUI 检测、旋转/迁移与测量盾。
                ViewMonitor.start()
                if !launcherHooked {
                    // 上游执行按钮入口变化时无法感知开关，退化为面板常显，不影响选择能力。
                    activityHandler?(true)
                }
            } else if preference == .viewMonitorWithFallback {
                startFallback(sink: sink)
            }
        }
    }

    public func stop() {
        ViewMonitorSelectionHook.handler = nil
        ViewMonitorSelectionHook.activityHandler = nil
        if mode == .viewMonitor {
            ViewMonitor.stop()
        }
        fallback?.stop()
        fallback = nil
        chainAnchors.removeAll()
        sink = nil
        lastWindow = nil
        mode = .none
        activityHandler?(false)
    }

    /// 为「显示视图链」构建节点链：当前元素向上到根视图，向下到直接子元素。
    public func viewChain(for snapshot: ElementSnapshot) -> [ViewChainNode] {
        let fallbackNode = ViewChainNode(
            title: snapshot.className,
            depth: 0,
            isCustomNamed: false,
            isSelectedElement: true,
            snapshot: snapshot
        )
        guard let window = resolveWindow() else {
            chainAnchors = [:]
            return [fallbackNode]
        }
        let builder = ViewChainBuilder(scanner: scanner)
        guard let anchor = builder.resolveAnchor(for: snapshot, in: window) else {
            chainAnchors = [:]
            return [fallbackNode]
        }
        let result = builder.build(around: anchor, in: window)
        guard !result.nodes.isEmpty else {
            chainAnchors = [:]
            return [fallbackNode]
        }
        chainAnchors = result.anchors
        return result.nodes
    }

    /// 以视图链中的某个节点为新的中心重新构建链（确认「选中该元素」后调用）。
    public func viewChain(around node: ViewChainNode) -> [ViewChainNode] {
        guard let window = resolveWindow(), let anchor = chainAnchors[node.id] else {
            return viewChain(for: node.snapshot)
        }
        let builder = ViewChainBuilder(scanner: scanner)
        let result = builder.build(around: anchor, in: window)
        guard !result.nodes.isEmpty else {
            return [node]
        }
        chainAnchors = result.anchors
        return result.nodes
    }

    /// 重置时清除上游的选中态：取消所有选择按钮的选中与描边，隐藏上游信息面板。
    public func clearUpstreamSelection() {
        switch mode {
        case .viewMonitor:
            guard let window = resolveWindow() else { return }
            deselectUpstreamButtons(in: window, keeping: nil)
            hideUpstreamInfoPanel(in: window)
        case .builtIn:
            fallback?.clearSelection()
        case .none:
            break
        }
        chainAnchors.removeAll()
    }

    private func resolveWindow() -> UIWindow? {
        if let lastWindow, lastWindow.windowScene != nil, !WindowResolver.isDebugOverlay(lastWindow) {
            return lastWindow
        }
        return WindowResolver.keyWindow
    }

    private func startFallback(sink: any SelectionSink) {
        mode = .builtIn
        let source = BuiltInSelectionSource()
        fallback = source
        source.start(sink: sink)
        activityHandler?(true)
    }

    // MARK: - ViewMonitor 选择事件处理

    private func handleElementTap(_ button: UIView) {
        // 信息面板层始终只做回显，绝不允许被当作可选目标。
        guard let window = button.window, !WindowResolver.isDebugOverlay(window) else { return }
        lastWindow = window
        if hidesUpstreamInfoPanel {
            hideUpstreamInfoPanel(in: window)
        }
        // 每次点击都视为选中：ViewMonitor 的 toggle 语义再次点击会取消选中，
        // 这里强制保持选中，保证同一元素可以连续回显到不同槽位。
        if let control = button as? UIControl {
            control.isSelected = true
        }
        clearUpstreamSelectionBorders(in: window, keeping: button)
        let frame = button.convert(button.bounds, to: window)
        let snapshot = scanner.snapshot(in: window, matching: frame)
        sink?.receive(SelectionEvent(snapshot: snapshot))
    }

    /// 清除 ViewMonitor 自带的红蓝切换描边：A 红 / B 蓝统一由面板层按槽位绘制。
    private func clearUpstreamSelectionBorders(in window: UIWindow, keeping selected: UIView) {
        deselectUpstreamButtons(in: window, keeping: selected)
    }

    private func deselectUpstreamButtons(in window: UIWindow, keeping selected: UIView?) {
        for subview in window.subviews {
            let name = ElementScanner.className(of: subview)
            guard name == "MonitorButton" else { continue }
            subview.layer.borderWidth = 0
            subview.layer.borderColor = nil
            if let control = subview as? UIControl {
                control.isSelected = (subview === selected)
            }
        }
    }

    /// 隐藏 ViewMonitor 自带的单一 InfoView，避免与 A/B 两个列表重复。
    /// 只依赖稳定的 accessibilityIdentifier（2.4.0 起提供），找不到时静默跳过。
    private func hideUpstreamInfoPanel(in window: UIWindow) {
        for subview in window.subviews where subview.accessibilityIdentifier == "ViewMonitor.infoView" {
            subview.isHidden = true
        }
    }
}
#endif
