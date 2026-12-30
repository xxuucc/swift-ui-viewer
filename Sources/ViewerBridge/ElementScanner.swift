#if canImport(UIKit)
import UIKit
import ViewerCore

/// 从窗口视图树中提取 ElementSnapshot。
/// 扫描规则与 ViewMonitor（ViewHierarchyScanner / AccessibilityElementScanner / ViewInspector）
/// 保持一致，以便 hook 捕获的按钮 frame 能与上游的选择目标一一对应。
/// 这里只产出本库的稳定领域模型，不引用任何 ViewMonitor 内部类型。
@MainActor
struct ElementScanner {
    /// 与 ViewMonitor MonitorConfiguration.default.rejectedTag 一致。
    static let upstreamRejectedTag = ViewerOverlayTag.upstreamRejected
    /// 本库自身覆盖层使用的 tag，避免扫描到调试 UI。
    static let viewerOverlayTag = ViewerOverlayTag.viewerInternal

    /// 扫描到的一个可选目标：UIKit 视图或 SwiftUI accessibility 元素。
    struct ScannedTarget {
        let snapshot: ElementSnapshot
        let view: UIView?
        let element: NSObject?
        let kind: String?
        let hostingView: UIView?
    }

    private let rejectedClassNames: Set<String> = [
        "MonitorButton",
        "MonitorLauncherButton",
        "InfoView",
        "UITabBar",
        "UINavigationBar",
        "_UILayoutGuide",
        "SwiftUIViewMonitorPanel",
        "SwiftUIViewMonitorShield",
        "SwiftUIViewMonitorSelectionButton",
    ]

    func targets(in root: UIView) -> [ScannedTarget] {
        guard let window = root as? UIWindow ?? root.window else { return [] }
        return targets(in: root, window: window, activePage: Self.activePageView(in: window))
    }

    /// 仅扫描指定页面（最上层页面根视图）内的目标；`activePage == nil` 时不按页面过滤。
    func targets(in root: UIView, activePage: UIView?) -> [ScannedTarget] {
        guard let window = root as? UIWindow ?? root.window else { return [] }
        return targets(in: root, window: window, activePage: activePage)
    }

    private func targets(in root: UIView, window: UIWindow, activePage: UIView?) -> [ScannedTarget] {
        // 调试 UI 所在覆盖窗口 / 被上游标记拒绝的视图永不参与扫描。
        guard window.tag != Self.upstreamRejectedTag, window.tag != Self.viewerOverlayTag else { return [] }
        var seenElements = Set<ObjectIdentifier>()
        return collect(
            in: root,
            window: window,
            underHostingView: false,
            activePage: activePage,
            seenElements: &seenElements
        )
    }

    /// 当前最上层页面的根视图（presentedViewController 链末端）。
    /// fullScreenCover / sheet / alert 盖住的页面视图仍留在 window 层级里，
    /// 其 accessibility 元素以旧 frame 暴露；只扫描最上层页面才能避免选到被遮挡页面的内容。
    static func activePageView(in window: UIWindow) -> UIView? {
        guard var top = window.rootViewController else { return nil }
        while let presented = top.presentedViewController {
            top = presented
        }
        return top.view
    }

    private func isOnActivePage(_ view: UIView, activePage: UIView?) -> Bool {
        guard let activePage else { return true }
        return view === activePage || view.isDescendant(of: activePage)
    }

    func snapshots(in root: UIView) -> [ElementSnapshot] {
        targets(in: root).map(\.snapshot)
    }

    func snapshots(in root: UIView, activePage: UIView?) -> [ElementSnapshot] {
        targets(in: root, activePage: activePage).map(\.snapshot)
    }

    /// 找到与按钮 frame 对应的快照；找不到时合成一个最小快照，保证点击始终有回显。
    func snapshot(in root: UIView, matching frame: CGRect) -> ElementSnapshot {
        let candidates = snapshots(in: root)
        if let exact = candidates.min(by: { distance($0.frame, to: frame) < distance($1.frame, to: frame) }),
           distance(exact.frame, to: frame) <= 1.0 {
            return exact
        }
        return ElementSnapshot(
            className: "UIView",
            frame: Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        )
    }

    private func distance(_ rect: Rect, to frame: CGRect) -> Double {
        abs(rect.origin.x - frame.minX) +
        abs(rect.origin.y - frame.minY) +
        abs(rect.size.width - frame.width) +
        abs(rect.size.height - frame.height)
    }

    private func collect(
        in view: UIView,
        window: UIWindow,
        underHostingView: Bool,
        activePage: UIView?,
        seenElements: inout Set<ObjectIdentifier>
    ) -> [ScannedTarget] {
        guard !isRejected(view) else { return [] }
        var result: [ScannedTarget] = []
        let onActivePage = isOnActivePage(view, activePage: activePage)
        if isTarget(view), onActivePage {
            result.append(ScannedTarget(
                snapshot: snapshot(of: view, in: window),
                view: view,
                element: nil,
                kind: nil,
                hostingView: nil
            ))
        }
        let inHostingSubtree = underHostingView || Self.isHostingView(view)
        if inHostingSubtree, onActivePage {
            let hosting = hostingView(of: view) ?? view
            for info in accessibilityTargets(in: view) {
                let element = info.element
                guard seenElements.insert(ObjectIdentifier(element)).inserted else { continue }
                result.append(ScannedTarget(
                    snapshot: snapshot(of: element, kind: info.kind, in: window),
                    view: nil,
                    element: element,
                    kind: info.kind,
                    hostingView: hosting
                ))
            }
        }
        for subview in view.subviews {
            result.append(contentsOf: collect(
                in: subview,
                window: window,
                underHostingView: inHostingSubtree,
                activePage: activePage,
                seenElements: &seenElements
            ))
        }
        return result
    }

    /// 向上查找最近的 hosting view（accessibility 元素可能挂在 hosting view 的成员视图上）。
    private func hostingView(of view: UIView) -> UIView? {
        var current: UIView? = view
        while let candidate = current {
            if Self.isHostingView(candidate) { return candidate }
            current = candidate.superview
        }
        return nil
    }

    private func isRejected(_ view: UIView) -> Bool {
        if view.tag == Self.upstreamRejectedTag || view.tag == Self.viewerOverlayTag { return true }
        return rejectedClassNames.contains(Self.className(of: view))
    }

    private func isTarget(_ view: UIView) -> Bool {
        view is UILabel || view is UIImageView || view is UIButton
    }

    static func isHostingView(_ view: UIView) -> Bool {
        if String(describing: type(of: view)).hasPrefix("_UIHostingView") { return true }
        // fullScreenCover 等提示页的宿主是 `_UIHostingView` 的嵌套子类，
        // `String(describing:)` 只会得到 "HostingView"，需要沿父类链判定。
        var cls: AnyClass? = class_getSuperclass(type(of: view))
        while let current = cls {
            if NSStringFromClass(current).contains("_UIHostingView") { return true }
            cls = class_getSuperclass(current)
        }
        return false
    }

    /// 宿主视图对应的 `_UIHostingView<Content>` 运行时类型名。
    /// 嵌套宿主子类自身的类型名不含泛型参数，需沿父类链取到 `_UIHostingView<...>` 这一层。
    static func hostingTypeName(of view: UIView) -> String {
        let own = _typeName(type(of: view), qualified: true)
        if own.contains("_UIHostingView<") { return own }
        var cls: AnyClass? = class_getSuperclass(type(of: view))
        while let current = cls {
            let name = _typeName(current, qualified: true)
            if name.contains("_UIHostingView<") { return name }
            cls = class_getSuperclass(current)
        }
        return own
    }

    /// SwiftUI 在 hostingView 子树上发布的 accessibility 元素。
    private func accessibilityTargets(in view: UIView) -> [(element: NSObject, kind: String)] {
        var result: [(NSObject, String)] = []
        func walk(_ elements: [Any]) {
            for case let element as NSObject in elements {
                if element is UIView { continue }
                if element.isAccessibilityElement, let kind = kind(of: element.accessibilityTraits) {
                    result.append((element, kind))
                }
                walk(element.accessibilityElements ?? [])
            }
        }
        walk(view.accessibilityElements ?? [])
        return result
    }

    private func kind(of traits: UIAccessibilityTraits) -> String? {
        if traits.contains(.button) { return "Button" }
        if traits.contains(.image) { return "Image" }
        if traits.contains(.staticText) { return "Text" }
        return nil
    }

    func snapshot(of view: UIView, in window: UIWindow) -> ElementSnapshot {
        let frame = window.convert(view.bounds, from: view)
        let label = textLabel(of: view)
        let font: ElementSnapshot.FontInfo? = {
            guard let label, let uiFont = label.font else { return nil }
            return ElementSnapshot.FontInfo(
                familyName: uiFont.familyName,
                pointSize: Double(uiFont.pointSize),
                colorHex: label.textColor?.viewerHexString
            )
        }()
        return ElementSnapshot(
            className: Self.className(of: view),
            frame: Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height),
            backgroundColorHex: view.backgroundColor?.viewerHexString,
            alpha: Double(view.alpha),
            cornerRadius: Double(view.layer.cornerRadius),
            text: nil,
            font: font
        )
    }

    func snapshot(of element: NSObject, kind: String, in window: UIWindow) -> ElementSnapshot {
        let screenFrame = element.accessibilityFrame
        let frame = window.coordinateSpace.convert(screenFrame, from: window.screen.coordinateSpace)
        return ElementSnapshot(
            className: kind,
            frame: Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height),
            text: element.accessibilityLabel
        )
    }

    private func textLabel(of view: UIView) -> UILabel? {
        switch view {
        case let label as UILabel: return label
        case let button as UIButton: return button.titleLabel
        default: return nil
        }
    }

    static func className(of object: AnyObject) -> String {
        let objectClass: AnyClass = (object as? NSObject)?.classForCoder ?? type(of: object)
        return NSStringFromClass(objectClass).components(separatedBy: ".").last ?? ""
    }
}

extension ElementSnapshot {
    /// 复制快照并替换展示用类名（视图链容器节点 / 宿主视图命名）。
    func replacingClassName(_ className: String) -> ElementSnapshot {
        ElementSnapshot(
            id: id,
            className: className,
            frame: frame,
            backgroundColorHex: backgroundColorHex,
            alpha: alpha,
            cornerRadius: cornerRadius,
            text: text,
            font: font
        )
    }
}

private extension UIColor {
    /// `RRGGBB`；兼容灰度等颜色空间。
    var viewerHexString: String? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        let channel: (CGFloat) -> Int = { Int((max(0, min(1, $0)) * 255).rounded()) }
        return String(format: "%02x%02x%02x", channel(red), channel(green), channel(blue))
    }
}
#endif
