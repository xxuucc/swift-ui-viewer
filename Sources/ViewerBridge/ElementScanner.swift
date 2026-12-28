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
    static let upstreamRejectedTag = 5_292_739
    /// 本库自身覆盖层使用的 tag，避免扫描到调试 UI。
    static let viewerOverlayTag = 5_292_740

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

    func snapshots(in root: UIView) -> [ElementSnapshot] {
        guard let window = root as? UIWindow ?? root.window else { return [] }
        var seenElements = Set<ObjectIdentifier>()
        return collect(in: root, window: window, underHostingView: false, seenElements: &seenElements)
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
        seenElements: inout Set<ObjectIdentifier>
    ) -> [ElementSnapshot] {
        guard !isRejected(view) else { return [] }
        var result: [ElementSnapshot] = []
        if isTarget(view) {
            result.append(snapshot(of: view, in: window))
        }
        let inHostingSubtree = underHostingView || isHostingView(view)
        if inHostingSubtree {
            for info in accessibilityTargets(in: view) {
                let element = info.element
                guard seenElements.insert(ObjectIdentifier(element)).inserted else { continue }
                result.append(snapshot(of: element, kind: info.kind, in: window))
            }
        }
        for subview in view.subviews {
            result.append(contentsOf: collect(in: subview, window: window, underHostingView: inHostingSubtree, seenElements: &seenElements))
        }
        return result
    }

    private func isRejected(_ view: UIView) -> Bool {
        if view.tag == Self.upstreamRejectedTag || view.tag == Self.viewerOverlayTag { return true }
        return rejectedClassNames.contains(Self.className(of: view))
    }

    private func isTarget(_ view: UIView) -> Bool {
        view is UILabel || view is UIImageView || view is UIButton
    }

    private func isHostingView(_ view: UIView) -> Bool {
        String(describing: type(of: view)).hasPrefix("_UIHostingView")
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

    private func snapshot(of view: UIView, in window: UIWindow) -> ElementSnapshot {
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

    private func snapshot(of element: NSObject, kind: String, in window: UIWindow) -> ElementSnapshot {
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
