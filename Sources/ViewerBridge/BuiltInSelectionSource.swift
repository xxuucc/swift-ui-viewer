#if canImport(UIKit)
import UIKit
import ViewerCore

/// 内置降级选择源。
/// 当上游 ViewMonitor 的版本变化导致 hook 无法挂接时，由桥接层自动启用：
/// 复刻 ViewMonitor 的「开启调试 → 点击元素 → 当前红色 / 上一次蓝色」交互，
/// 保证上层 A/B 信息列表与相对偏移始终可用，不会因升级直接失效。
@MainActor
final class BuiltInSelectionSource: NSObject, SelectionSource {
    private let scanner = ElementScanner()
    private weak var sink: (any SelectionSink)?
    private weak var rootView: UIView?
    private var shield: UIView?
    private var buttons: [UIButton] = []
    private var observing = false
    private var pendingReload = false

    func start(sink: any SelectionSink) {
        self.sink = sink
        reload()
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(orientationChanged),
                name: UIDevice.orientationDidChangeNotification,
                object: nil
            )
        }
    }

    func stop() {
        NotificationCenter.default.removeObserver(self, name: UIDevice.orientationDidChangeNotification, object: nil)
        observing = false
        teardown()
        sink = nil
    }

    private func reload() {
        guard let window = WindowResolver.keyWindow else { return }
        teardown()
        rootView = window

        let shield = UIView(frame: window.bounds)
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shield.backgroundColor = .clear
        shield.tag = ElementScanner.viewerOverlayTag
        shield.accessibilityIdentifier = "SwiftUIViewMonitor.shield"
        window.addSubview(shield)
        self.shield = shield

        for snapshot in scanner.snapshots(in: window) {
            let frame = CGRect(
                x: snapshot.frame.origin.x,
                y: snapshot.frame.origin.y,
                width: snapshot.frame.size.width,
                height: snapshot.frame.size.height
            )
            guard frame.width > 0, frame.height > 0 else { continue }
            let button = UIButton(type: .custom)
            button.frame = frame
            button.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.2)
            button.tag = ElementScanner.viewerOverlayTag
            button.accessibilityIdentifier = "SwiftUIViewMonitor.selectionButton"
            button.addTarget(self, action: #selector(select(_:)), for: .touchUpInside)
            window.addSubview(button)
            buttons.append(button)
        }
    }

    /// 重置时清除选中态（A/B 都为空 → 回到未选中任何元素的状态）。
    func clearSelection() {
        for button in buttons {
            button.isSelected = false
        }
    }

    private func teardown() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll()
        shield?.removeFromSuperview()
        shield = nil
        rootView = nil
    }

    @objc(builtInSelectionSourceSelect:)
    private func select(_ button: UIButton) {
        guard let window = rootView else { return }
        // A 红 / B 蓝的描边由面板层按槽位统一绘制，这里只维护选中态与事件转发。
        for other in buttons {
            other.isSelected = (other === button)
        }
        let snapshot = scanner.snapshot(in: window, matching: button.frame)
        sink?.receive(SelectionEvent(snapshot: snapshot))
    }

    @objc private func orientationChanged() {
        guard !pendingReload else { return }
        pendingReload = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingReload = false
            self.reload()
        }
    }
}
#endif
