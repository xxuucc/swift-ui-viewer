#if canImport(UIKit)
import SwiftUI
import UIKit
import ViewerCore

/// 除面板自身子视图外不拦截任何触摸的覆盖窗口。
/// `canBecomeKey` 必须为 false：否则点击面板（如重置按钮）可能让覆盖窗口成为 keyWindow，
/// ViewMonitor 下次 reload 会把面板 SwiftUI 元素当成可选目标，页面元素反而失去选择按钮。
private final class PassthroughWindow: UIWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeFocused: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// 将 A/B 面板、高亮框与视图链列表挂载到独立穿透窗口。
///
/// 放在单独窗口的好处：
/// - 不会被 ViewMonitor 的盾视图覆盖，也不会挡住 ViewMonitor 的测量按钮；
/// - 面板只在 ViewMonitor 开关开启后显示，关闭时完全不拦截触摸；
/// - 宿主视图通过约束与面板四边贴合，避免 autoresizing 把透明区域放大后遮挡选择。
@MainActor
public final class ViewerPanelHost {
    private let model: ViewerPanelModel
    private let panelWidth: Double
    private let chainWidth: Double = 230

    private var window: PassthroughWindow?
    private weak var lastAppWindow: UIWindow?
    private var panel: UIView?
    private var hosting: UIHostingController<ViewerPanelView>?
    private var borderA: UIView?
    private var borderB: UIView?
    private var borderCandidate: UIView?
    private var dismissCatcher: UIControl?
    private var chainContainer: UIView?
    private var chainHosting: UIHostingController<ViewChainListView>?

    /// ViewMonitor 开关是否开启（开启后才显示 A/B 面板与高亮框）。
    private var isActive = false
    private var panelOrigin: CGPoint?
    private var dragOrigin: CGPoint?

    public init(model: ViewerPanelModel, panelWidth: Double) {
        self.model = model
        self.panelWidth = panelWidth
        model.onStateChange = { [weak self] _ in self?.handleStateChanged() }
        model.onChainChange = { [weak self] _, _ in self?.handleChainChanged() }
    }

    /// 切换 ViewMonitor 开关状态：开启显示面板，关闭隐藏面板并清空高亮。
    public func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if !active {
            dragOrigin = nil
            model.hideChain()
        }
        applyActiveState()
    }

    /// 挂载到应用窗口。在 ViewMonitor.start() 之前调用，避免面板的 hosting controller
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
        // 使用上游约定的拒绝 tag：即使上游误扫覆盖窗口也会整棵跳过本库调试 UI。
        overlay.tag = ViewerOverlayTag.upstreamRejected

        // 1. A 红 / B 蓝高亮框 + 视图链候选框（不拦截触摸，位于面板之下）
        let borderA = Self.makeBorderView(color: .systemRed)
        let borderB = Self.makeBorderView(color: .systemBlue)
        let borderCandidate = Self.makeCandidateBorderView()
        overlay.addSubview(borderA)
        overlay.addSubview(borderB)
        overlay.addSubview(borderCandidate)

        // 2. 主面板
        let hosting = UIHostingController(rootView: ViewerPanelView(
            model: model,
            panelWidth: panelWidth,
            onDragBegan: { [weak self] in self?.beginDrag() },
            onDragChanged: { [weak self] translation in self?.updateDrag(translation: translation) },
            onDragEnded: { [weak self] in self?.endDrag() }
        ))
        hosting.view.backgroundColor = .clear
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        // 信息面板只做回显：不暴露任何 accessibility 元素，避免被选层工具识别为可选目标。
        hosting.view.accessibilityElementsHidden = true

        let panel = UIView(frame: .zero)
        panel.tag = ViewerOverlayTag.upstreamRejected
        panel.accessibilityIdentifier = "SwiftUIViewMonitor.panel"
        panel.backgroundColor = .clear
        panel.clipsToBounds = true
        panel.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: panel.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
        ])
        panel.isHidden = true
        overlay.addSubview(panel)

        // 3. 点击非列表区域收起视图链的透明遮罩
        let catcher = UIControl(frame: overlay.bounds)
        catcher.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        catcher.backgroundColor = .clear
        catcher.isHidden = true
        catcher.accessibilityIdentifier = "SwiftUIViewMonitor.chainDismissCatcher"
        catcher.addTarget(self, action: #selector(dismissChainTapped), for: .touchUpInside)
        overlay.addSubview(catcher)

        // 4. 视图链浮动列表
        let chainHosting = UIHostingController(rootView: ViewChainListView(model: model, listWidth: chainWidth))
        chainHosting.view.backgroundColor = .clear
        chainHosting.view.translatesAutoresizingMaskIntoConstraints = false
        chainHosting.view.accessibilityElementsHidden = true
        let chainContainer = UIView(frame: .zero)
        chainContainer.backgroundColor = .clear
        chainContainer.isHidden = true
        chainContainer.tag = ViewerOverlayTag.upstreamRejected
        chainContainer.accessibilityIdentifier = "SwiftUIViewMonitor.chainList"
        chainContainer.addSubview(chainHosting.view)
        NSLayoutConstraint.activate([
            chainHosting.view.leadingAnchor.constraint(equalTo: chainContainer.leadingAnchor),
            chainHosting.view.trailingAnchor.constraint(equalTo: chainContainer.trailingAnchor),
            chainHosting.view.topAnchor.constraint(equalTo: chainContainer.topAnchor),
            chainHosting.view.bottomAnchor.constraint(equalTo: chainContainer.bottomAnchor),
        ])
        overlay.addSubview(chainContainer)

        window = overlay
        self.panel = panel
        self.hosting = hosting
        self.borderA = borderA
        self.borderB = borderB
        self.borderCandidate = borderCandidate
        self.dismissCatcher = catcher
        self.chainContainer = chainContainer
        self.chainHosting = chainHosting
        panelOrigin = defaultPanelOrigin()

        applyActiveState()
    }

    /// 旋转或窗口尺寸变化后重新布局。
    public func updateLayout() {
        guard let appWindow = lastAppWindow else { return }
        window?.frame = appWindow.frame
        relayout()
        updateHighlights()
    }

    public func hide() {
        panel?.removeFromSuperview()
        window?.isHidden = true
        window = nil
        panel = nil
        hosting = nil
        borderA = nil
        borderB = nil
        borderCandidate = nil
        dismissCatcher?.removeFromSuperview()
        dismissCatcher = nil
        chainContainer?.removeFromSuperview()
        chainContainer = nil
        chainHosting = nil
        lastAppWindow = nil
        panelOrigin = nil
        dragOrigin = nil
        isActive = false
    }

    // MARK: - 显隐与布局

    private func applyActiveState() {
        guard let panel else { return }
        panel.isHidden = !isActive
        updateHighlights()
        if isActive {
            if panelOrigin == nil {
                panelOrigin = defaultPanelOrigin()
            }
            relayout()
        } else {
            layoutChainList()
        }
    }

    private func defaultPanelOrigin() -> CGPoint {
        guard let overlay = window else { return .zero }
        let width = CGFloat(panelWidth)
        let x = max(8, overlay.bounds.width - width - 12)
        let y = overlay.safeAreaInsets.top + 76
        return CGPoint(x: x, y: y)
    }

    private func relayout() {
        guard let panel, let hosting, let overlay = window else { return }
        let width = CGFloat(panelWidth)
        let maxHeight = max(140, overlay.bounds.height - 24)
        var height = hosting.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        if !height.isFinite || height <= 0 { height = 180 }
        height = min(max(height.rounded(.up), 80), maxHeight)
        let size = CGSize(width: width, height: height)

        var origin = panelOrigin ?? defaultPanelOrigin()
        origin.x = min(max(8, origin.x), max(8, overlay.bounds.width - width - 8))
        origin.y = min(max(8, origin.y), max(8, overlay.bounds.height - height - 8))
        panelOrigin = origin
        panel.frame = CGRect(origin: origin, size: size)
        layoutChainList()
    }

    private func layoutChainList() {
        guard let panel, let overlay = window, let container = chainContainer, let chainHosting else { return }
        guard isActive, model.chainVisible else {
            container.isHidden = true
            dismissCatcher?.isHidden = true
            return
        }
        dismissCatcher?.isHidden = false
        let width = CGFloat(chainWidth)
        let maxHeight = min(340, max(120, overlay.bounds.height - 32))
        var height = chainHosting.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        if !height.isFinite || height <= 0 { height = 120 }
        height = min(max(height.rounded(.up), 80), maxHeight)
        let size = CGSize(width: width, height: height)

        let gap: CGFloat = 8
        var origin = CGPoint(x: panel.frame.minX - width - gap, y: panel.frame.minY)
        if origin.x < 8 {
            let rightX = panel.frame.maxX + gap
            if rightX + width <= overlay.bounds.width - 8 {
                origin.x = rightX
            } else {
                origin.x = min(max(8, panel.frame.minX), max(8, overlay.bounds.width - width - 8))
                origin.y = panel.frame.maxY + gap
                if origin.y + height > overlay.bounds.height - 8 {
                    origin.y = max(8, panel.frame.minY - gap - height)
                }
            }
        }
        origin.x = min(max(8, origin.x), max(8, overlay.bounds.width - width - 8))
        origin.y = min(max(8, origin.y), max(8, overlay.bounds.height - height - 8))
        container.frame = CGRect(origin: origin, size: size)
        container.isHidden = false
    }

    // MARK: - 状态与视图链变化

    private func handleStateChanged() {
        guard window != nil, isActive else { return }
        updateHighlights()
        hosting?.view.layoutIfNeeded()
        relayout()
        // SwiftUI 内容布局在后续 runloop / 帧提交后才完成，补两次高度适配。
        DispatchQueue.main.async { [weak self] in self?.relayout() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.relayout() }
    }

    private func handleChainChanged() {
        guard window != nil else { return }
        updateCandidateHighlight()
        layoutChainList()
        DispatchQueue.main.async { [weak self] in
            self?.updateCandidateHighlight()
            self?.layoutChainList()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.updateCandidateHighlight()
            self?.layoutChainList()
        }
    }

    @objc private func dismissChainTapped() {
        model.hideChain()
    }

    // MARK: - A 红 / B 蓝高亮框

    private static func makeBorderView(color: UIColor) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.isHidden = true
        view.layer.borderWidth = 2
        view.layer.borderColor = color.cgColor
        view.layer.cornerRadius = 3
        view.accessibilityIdentifier = "SwiftUIViewMonitor.highlight"
        return view
    }

    /// 视图链待确认节点的候选框：橙色，与 A/B 固定红蓝框区分。
    private static func makeCandidateBorderView() -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.isHidden = true
        view.layer.borderWidth = 2
        view.layer.borderColor = UIColor.systemOrange.cgColor
        view.layer.cornerRadius = 3
        view.accessibilityIdentifier = "SwiftUIViewMonitor.candidateHighlight"
        return view
    }

    private func updateHighlights() {
        guard let overlay = window, let appWindow = lastAppWindow else { return }
        applyHighlight(borderA, frame: model.state.slotA?.frame, appWindow: appWindow, overlay: overlay)
        applyHighlight(borderB, frame: model.state.slotB?.frame, appWindow: appWindow, overlay: overlay)
        updateCandidateHighlight()
    }

    /// 视图链中点击节点后，在画布上框选该元素区域等待确认。
    private func updateCandidateHighlight() {
        guard let overlay = window, let appWindow = lastAppWindow else { return }
        let frame = model.chainVisible ? model.pendingChainSelection?.snapshot.frame : nil
        applyHighlight(borderCandidate, frame: frame, appWindow: appWindow, overlay: overlay)
    }

    private func applyHighlight(_ view: UIView?, frame: Rect?, appWindow: UIWindow, overlay: UIWindow) {
        guard let view else { return }
        guard isActive, let frame else {
            view.isHidden = true
            return
        }
        let rect = CGRect(x: frame.origin.x, y: frame.origin.y, width: frame.size.width, height: frame.size.height)
        let converted = appWindow.convert(rect, to: overlay)
        view.frame = converted
        view.isHidden = converted.width <= 0 || converted.height <= 0
    }

    // MARK: - 标题行长按拖动

    private func beginDrag() {
        guard let panel, dragOrigin == nil else { return }
        dragOrigin = panel.frame.origin
    }

    private func updateDrag(translation: CGSize) {
        guard isActive, let panel, let overlay = window, let start = dragOrigin else { return }
        let width = panel.bounds.width
        let height = panel.bounds.height
        let x = min(max(4, start.x + translation.width), max(4, overlay.bounds.width - width - 4))
        let y = min(max(4, start.y + translation.height), max(4, overlay.bounds.height - height - 4))
        let origin = CGPoint(x: x, y: y)
        panelOrigin = origin
        panel.frame = CGRect(origin: origin, size: panel.bounds.size)
        layoutChainList()
    }

    private func endDrag() {
        dragOrigin = nil
        relayout()
    }
}
#endif
