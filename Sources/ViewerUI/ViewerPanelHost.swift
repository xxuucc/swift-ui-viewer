#if canImport(UIKit)
import SwiftUI
import UIKit
import ViewerCore

/// 除子视图外不拦截任何触摸的覆盖窗口，保证 ViewMonitor 的按钮仍可点击。
private final class PassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// 将 A/B 面板挂载到独立穿透窗口。
/// 放在单独窗口的好处：不会被 ViewMonitor 的盾视图或重新扫描盖住，
/// 也不会挡住 ViewMonitor 的执行/选择按钮。
@MainActor
public final class ViewerPanelHost {
    private static let overlayTag = 5_292_740

    private let model: ViewerPanelModel
    private let panelWidth: Double
    private var window: PassthroughWindow?
    private var panel: UIView?
    private var hosting: UIHostingController<ViewerPanelView>?
    private weak var lastAppWindow: UIWindow?

    public init(model: ViewerPanelModel, panelWidth: Double) {
        self.model = model
        self.panelWidth = panelWidth
    }

    /// 必须在 ViewMonitor.start() 之前调用，避免本类的 hosting controller
    /// 触发 ViewMonitor 对 UIViewController.viewDidAppear 的全局 swizzling。
    public func show(on appWindow: UIWindow) {
        hide()
        lastAppWindow = appWindow

        guard let scene = appWindow.windowScene else { return }
        let overlay = PassthroughWindow(windowScene: scene)
        overlay.windowLevel = appWindow.windowLevel + 1
        overlay.frame = appWindow.frame
        overlay.backgroundColor = .clear
        overlay.isHidden = false
        overlay.tag = Self.overlayTag

        let hosting = UIHostingController(rootView: ViewerPanelView(model: model, panelWidth: panelWidth))
        hosting.view.backgroundColor = .clear
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let panel = UIView(frame: .zero)
        panel.tag = Self.overlayTag
        panel.accessibilityIdentifier = "SwiftUIViewMonitor.panel"
        panel.backgroundColor = .clear
        panel.addSubview(hosting.view)
        panel.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))

        overlay.addSubview(panel)
        window = overlay
        self.panel = panel
        self.hosting = hosting
        layout(in: appWindow)
    }

    public func updateLayout() {
        guard let appWindow = lastAppWindow else { return }
        window?.frame = appWindow.frame
        layout(in: appWindow)
    }

    public func hide() {
        panel?.removeFromSuperview()
        window?.isHidden = true
        window = nil
        panel = nil
        hosting = nil
        lastAppWindow = nil
    }

    private func layout(in appWindow: UIWindow) {
        guard let panel, let hosting else { return }
        let width = CGFloat(panelWidth)
        let fitted = hosting.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        let height = min(fitted.height, max(120, appWindow.bounds.height - 140))
        hosting.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        let x = max(8, appWindow.bounds.width - width - 12)
        let y = appWindow.safeAreaInsets.top + 70
        panel.frame = CGRect(x: x, y: y, width: width, height: height)
    }

    @objc private func drag(_ sender: UIPanGestureRecognizer) {
        guard let panel, let overlay = panel.superview else { return }
        let translation = sender.translation(in: overlay)
        panel.center = CGPoint(
            x: min(max(8 + panel.bounds.width / 2, panel.center.x + translation.x),
                   overlay.bounds.width - 8 - panel.bounds.width / 2),
            y: min(max(8 + panel.bounds.height / 2, panel.center.y + translation.y),
                   overlay.bounds.height - 8 - panel.bounds.height / 2)
        )
        sender.setTranslation(.zero, in: overlay)
    }
}
#endif
