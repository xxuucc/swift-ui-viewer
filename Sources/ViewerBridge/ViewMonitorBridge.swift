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

    private let preference: SelectionSourcePreference
    private let hidesUpstreamInfoPanel: Bool
    private let scanner = ElementScanner()
    private weak var sink: (any SelectionSink)?
    private var fallback: BuiltInSelectionSource?
    private var mode: Mode = .none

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

        switch preference {
        case .builtIn:
            startFallback(sink: sink)

        case .viewMonitorOnly, .viewMonitorWithFallback:
            if ViewMonitorSelectionHook.install() {
                mode = .viewMonitor
                ViewMonitorSelectionHook.handler = { [weak self] button, isSelected in
                    guard let self,
                          let window = button.window ?? (button.superview as? UIWindow) else { return }
                    if self.hidesUpstreamInfoPanel {
                        self.hideUpstreamInfoPanel(in: window)
                    }
                    guard isSelected else { return }
                    let frame = button.convert(button.bounds, to: window)
                    let snapshot = self.scanner.snapshot(in: window, matching: frame)
                    self.sink?.receive(SelectionEvent(snapshot: snapshot))
                }
                // 复用 ViewMonitor 的启动、SwiftUI 检测、旋转/迁移、红蓝切换与上一次元素偏移。
                ViewMonitor.start()
            } else if preference == .viewMonitorWithFallback {
                startFallback(sink: sink)
            }
        }
    }

    public func stop() {
        ViewMonitorSelectionHook.handler = nil
        ViewMonitor.stop()
        fallback?.stop()
        fallback = nil
        sink = nil
        mode = .none
    }

    private func startFallback(sink: any SelectionSink) {
        mode = .builtIn
        let source = BuiltInSelectionSource()
        fallback = source
        source.start(sink: sink)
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
