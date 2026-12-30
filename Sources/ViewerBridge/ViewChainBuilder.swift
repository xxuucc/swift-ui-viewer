#if canImport(UIKit)
import UIKit
import ViewerCore

/// 为「显示视图链」构建以当前选中元素为中心的节点列表：
/// - 向上：父节点元素一直到根视图；
/// - 当前：选中元素自身（`isSelectedElement == true`）；
/// - 向下：当前元素下一层包含的直接子元素视图。
///
/// 每个节点都带一个锚点（`Anchor`），确认「是否选中该元素」后可以凭锚点
/// 重新以该节点为中心构建新的视图链，无需再次从快照反推。
///
/// - UIKit 目标：沿 superview 链向上回溯，直接子视图向下展开；跳过系统过渡容器；
///   自定义 UIView 子类显示类名，系统类显示类型名；遇到 SwiftUI 宿主视图时
///   用反修饰后的根视图 struct 名替换 `_UIHostingView<...>`。
/// - SwiftUI 目标：解析 `_UIHostingView` 运行时类型名中的根视图泛型参数，
///   还原 VStack / HStack / Text / Button 等静态层级，并把 accessibility 元素
///   按种类与顺序映射到对应叶子结点。
@MainActor
struct ViewChainBuilder {
    let scanner: ElementScanner

    /// 弱引用包装，避免视图链缓存延长视图生命周期。
    final class ViewBox {
        weak var view: UIView?

        init(_ view: UIView) {
            self.view = view
        }
    }

    /// SwiftUI accessibility 元素记录：既提供匹配用的 kind / frame，也保留原始快照。
    struct ElementRecord {
        let kind: String
        let frame: Rect
        let snapshot: ElementSnapshot
    }

    /// 视图链节点对应的元素锚点。
    enum Anchor {
        case uiKit(ViewBox)
        /// 能在静态类型骨架中定位的 SwiftUI 节点（容器或叶子）。
        case swiftUI(hosting: ViewBox, path: [Int], elements: [ElementRecord])
        /// 自定义根视图 struct 等无法从运行时类型名展开的情况：
        /// 以根视图类型 + 选中 accessibility 元素构成回退链。
        case swiftUIElement(hosting: ViewBox, snapshot: ElementSnapshot)
        /// 自定义根视图 struct 自身作为当前节点：向下直接展开 accessibility 元素。
        case swiftUIRootFallback(hosting: ViewBox)
    }

    struct BuildResult {
        let nodes: [ViewChainNode]
        /// 新生成节点的锚点表，供后续确认切换时重新居中构建。
        let anchors: [UUID: Anchor]
    }

    // MARK: - 入口

    /// 根据快照反推锚点：优先 UIKit 目标，其次 SwiftUI accessibility 元素。
    func resolveAnchor(for snapshot: ElementSnapshot, in window: UIWindow) -> Anchor? {
        let all = scanner.targets(in: window)
        if let matched = matchUIKitTarget(snapshot, in: all), let view = matched.view {
            return .uiKit(ViewBox(view))
        }
        if let matched = matchSwiftUITarget(snapshot, in: all), let hosting = matched.hostingView {
            if let anchor = swiftUIAnchor(for: matched, hosting: hosting, all: all) {
                return anchor
            }
            return .swiftUIElement(hosting: ViewBox(hosting), snapshot: matched.snapshot)
        }
        return nil
    }

    /// 以锚点为中心构建完整视图链（祖先 → 当前 → 直接子元素）。
    func build(around anchor: Anchor, in window: UIWindow) -> BuildResult {
        switch anchor {
        case .uiKit(let box):
            guard let view = box.view else { return BuildResult(nodes: [], anchors: [:]) }
            if ElementScanner.isHostingView(view) {
                let all = scanner.targets(in: window)
                if let rootAnchor = swiftUIRootAnchor(hosting: view, all: all) {
                    return build(around: rootAnchor, in: window)
                }
            }
            return uiKitResult(for: view, in: window)

        case .swiftUI(let box, let path, let records):
            guard let hosting = box.view else { return BuildResult(nodes: [], anchors: [:]) }
            return swiftUIResult(hosting: hosting, path: path, records: records, in: window)

        case .swiftUIElement(let box, let snapshot):
            guard let hosting = box.view else { return BuildResult(nodes: [], anchors: [:]) }
            return swiftUIFallbackResult(hosting: hosting, selected: snapshot, in: window)

        case .swiftUIRootFallback(let box):
            guard let hosting = box.view else { return BuildResult(nodes: [], anchors: [:]) }
            return swiftUIRootFallbackResult(hosting: hosting, in: window)
        }
    }

    // MARK: - 目标匹配

    private func matchUIKitTarget(_ snapshot: ElementSnapshot, in targets: [ElementScanner.ScannedTarget]) -> ElementScanner.ScannedTarget? {
        targets
            .filter { $0.view != nil && $0.snapshot.className == snapshot.className }
            .filter { rectDistance($0.snapshot.frame, snapshot.frame) <= 1.0 }
            .min { rectDistance($0.snapshot.frame, snapshot.frame) < rectDistance($1.snapshot.frame, snapshot.frame) }
    }

    private func matchSwiftUITarget(_ snapshot: ElementSnapshot, in targets: [ElementScanner.ScannedTarget]) -> ElementScanner.ScannedTarget? {
        // 优先按 snapshot 同一实例（uuid）匹配，其次按 frame + kind。
        if let sameID = targets.first(where: { $0.element != nil && $0.snapshot.id == snapshot.id }) {
            return sameID
        }
        return targets
            .filter { $0.element != nil && $0.snapshot.className == snapshot.className }
            .filter { rectDistance($0.snapshot.frame, snapshot.frame) <= 1.0 }
            .min { rectDistance($0.snapshot.frame, snapshot.frame) < rectDistance($1.snapshot.frame, snapshot.frame) }
    }

    private func rectDistance(_ a: Rect, _ b: Rect) -> Double {
        abs(a.origin.x - b.origin.x) + abs(a.origin.y - b.origin.y) +
        abs(a.size.width - b.size.width) + abs(a.size.height - b.size.height)
    }

    // MARK: - UIKit 视图链

    private func uiKitResult(for targetView: UIView, in window: UIWindow) -> BuildResult {
        var ancestors: [UIView] = []
        var current: UIView? = targetView
        while let view = current, !(view is UIWindow) {
            if view === targetView || !shouldSkipAncestor(view) {
                ancestors.append(view)
            }
            current = view.superview
        }
        ancestors.reverse()
        if ancestors.isEmpty {
            ancestors = [targetView]
        }

        var nodes: [ViewChainNode] = []
        var anchors: [UUID: Anchor] = [:]

        for (index, view) in ancestors.enumerated() {
            let isSelected = view === targetView
            let node = makeNode(for: view, depth: index, isSelected: isSelected, in: window)
            nodes.append(node)
            anchors[node.id] = .uiKit(ViewBox(view))
        }

        let childrenDepth = ancestors.count
        for child in displayableChildren(of: targetView) {
            let node = makeNode(for: child, depth: childrenDepth, isSelected: false, in: window)
            nodes.append(node)
            anchors[node.id] = .uiKit(ViewBox(child))
        }
        return BuildResult(nodes: nodes, anchors: anchors)
    }

    private func makeNode(for view: UIView, depth: Int, isSelected: Bool, in window: UIWindow) -> ViewChainNode {
        let info = displayInfo(for: view)
        var snapshot = scanner.snapshot(of: view, in: window)
        if snapshot.className != info.title {
            snapshot = snapshot.replacingClassName(info.title)
        }
        return ViewChainNode(
            title: info.title,
            depth: depth,
            isCustomNamed: info.isCustomNamed,
            isSelectedElement: isSelected,
            snapshot: snapshot
        )
    }

    /// 下一层直接子视图：过滤隐藏、零尺寸与系统内部容器。
    private func displayableChildren(of view: UIView) -> [UIView] {
        view.subviews.filter { child in
            guard !child.isHidden, child.alpha > 0.01 else { return false }
            guard child.bounds.width > 0.5, child.bounds.height > 0.5 else { return false }
            guard child.tag != ViewerOverlayTag.upstreamRejected,
                  child.tag != ViewerOverlayTag.viewerInternal else { return false }
            let name = ElementScanner.className(of: child)
            if name == "UITransitionView" || name == "UIDropShadowView" || name == "_UILayoutGuide" { return false }
            if name.hasPrefix("_") && !ElementScanner.isHostingView(child) { return false }
            return true
        }
    }

    private func shouldSkipAncestor(_ view: UIView) -> Bool {
        let name = ElementScanner.className(of: view)
        if name == "UITransitionView" || name == "UIDropShadowView" { return true }
        if ElementScanner.isHostingView(view) { return false }
        if name.hasPrefix("_") { return true }
        return false
    }

    /// 展示名与是否自定义类型。
    private func displayInfo(for view: UIView) -> (title: String, isCustomNamed: Bool) {
        if ElementScanner.isHostingView(view) {
            let typeName = ElementScanner.hostingTypeName(of: view)
            if let root = ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: typeName) {
                let skeleton = ViewTypeSkeletonBuilder.skeleton(from: root)
                if let first = skeleton.first {
                    return (first.title, first.isCustomNamed)
                }
                let custom = root.module.map { !ViewTypeSkeletonBuilder.systemModules.contains($0) } ?? false
                return (root.name, custom)
            }
            return ("SwiftUI.View", false)
        }
        let fullName = NSStringFromClass(type(of: view))
        if let dot = fullName.lastIndex(of: ".") {
            let module = String(fullName[..<dot])
            let name = String(fullName[fullName.index(after: dot)...])
            let custom = !ViewTypeSkeletonBuilder.systemModules.contains(module) && !name.hasPrefix("_")
            return (name, custom)
        }
        let name = fullName.components(separatedBy: ".").last ?? fullName
        let systemPrefix = name.hasPrefix("UI") || name.hasPrefix("_") || name.hasPrefix("CA") || name.hasPrefix("MK") || name.hasPrefix("AV")
        let inMainBundle = Bundle(for: type(of: view)) == Bundle.main
        return (name, !systemPrefix && inMainBundle)
    }

    // MARK: - SwiftUI 视图链

    private func elementRecords(hosting: UIView, all: [ElementScanner.ScannedTarget]) -> [ElementRecord] {
        all.filter { $0.hostingView === hosting && $0.kind != nil }.map { target in
            ElementRecord(
                kind: target.kind ?? "",
                frame: target.snapshot.frame,
                snapshot: target.snapshot
            )
        }
    }

    private func skeleton(for hosting: UIView) -> [ViewTypeSkeletonNode] {
        let hostingTypeName = ElementScanner.hostingTypeName(of: hosting)
        return ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: hostingTypeName)
            .map { ViewTypeSkeletonBuilder.skeleton(from: $0) } ?? []
    }

    /// 根视图展示名与是否自定义类型：优先取静态骨架首节点，骨架为空（如 `AnyView`）时退回根类型名。
    private func rootTypeInfo(for hosting: UIView) -> (title: String, isCustomNamed: Bool) {
        if let first = skeleton(for: hosting).first {
            return (first.title, first.isCustomNamed)
        }
        if let root = ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: ElementScanner.hostingTypeName(of: hosting)) {
            let custom = root.module.map { !ViewTypeSkeletonBuilder.systemModules.contains($0) } ?? false
            return (root.name, custom)
        }
        return ("SwiftUI.View", false)
    }

    /// SwiftUI 根锚点：骨架的第一个根节点。
    private func swiftUIRootAnchor(hosting: UIView, all: [ElementScanner.ScannedTarget]) -> Anchor? {
        let skeleton = self.skeleton(for: hosting)
        guard let first = skeleton.first else {
            return .swiftUIRootFallback(hosting: ViewBox(hosting))
        }
        // 自定义根视图 struct 或无可展开子节点的容器：向下用 accessibility 元素近似直接子元素。
        if first.children.isEmpty && first.kind == nil {
            return .swiftUIRootFallback(hosting: ViewBox(hosting))
        }
        return .swiftUI(
            hosting: ViewBox(hosting),
            path: [0],
            elements: elementRecords(hosting: hosting, all: all)
        )
    }

    private func swiftUIAnchor(for target: ElementScanner.ScannedTarget, hosting: UIView, all: [ElementScanner.ScannedTarget]) -> Anchor? {
        let records = elementRecords(hosting: hosting, all: all)
        let elements = records.map { ViewTypeChainMatcher.Element(kind: $0.kind, frame: $0.frame) }
        guard let selectedIndex = records.firstIndex(where: { $0.snapshot.id == target.snapshot.id }) else { return nil }
        let skeleton = self.skeleton(for: hosting)
        guard let match = ViewTypeChainMatcher.match(
            skeleton: skeleton,
            elements: elements,
            selectedElementIndex: selectedIndex
        ), let path = match.pathIndices.last else {
            return nil
        }
        return .swiftUI(hosting: ViewBox(hosting), path: path, elements: records)
    }

    private func swiftUIResult(
        hosting: UIView,
        path: [Int],
        records: [ElementRecord],
        in window: UIWindow
    ) -> BuildResult {
        let hostingSnapshot = scanner.snapshot(of: hosting, in: window)
        let skeleton = self.skeleton(for: hosting)
        let elements = records.map { ViewTypeChainMatcher.Element(kind: $0.kind, frame: $0.frame) }
        guard let match = ViewTypeChainMatcher.resolve(skeleton: skeleton, elements: elements, path: path) else {
            return BuildResult(nodes: [], anchors: [:])
        }

        let hostingBox = ViewBox(hosting)
        var nodes: [ViewChainNode] = []
        var anchors: [UUID: Anchor] = [:]

        for (index, node) in match.path.enumerated() {
            let isSelected = index == match.path.count - 1
            let frame = match.frames[index] ?? hostingSnapshot.frame
            let snapshot: ElementSnapshot
            if let recordSnapshot = matchingRecordSnapshot(for: node, frame: match.frames[index], records: records) {
                snapshot = recordSnapshot.replacingClassName(node.title)
            } else {
                snapshot = ElementSnapshot(className: node.title, frame: frame)
            }
            let chainNode = ViewChainNode(
                title: node.title,
                depth: index,
                isCustomNamed: node.isCustomNamed,
                isSelectedElement: isSelected,
                snapshot: snapshot
            )
            nodes.append(chainNode)
            anchors[chainNode.id] = .swiftUI(
                hosting: hostingBox,
                path: match.pathIndices[index],
                elements: records
            )
        }

        let childrenDepth = match.path.count
        for child in match.children {
            guard let frame = child.frame else { continue }
            let snapshot: ElementSnapshot
            if let elementIndex = child.elementIndex, records.indices.contains(elementIndex) {
                snapshot = records[elementIndex].snapshot.replacingClassName(child.node.title)
            } else {
                snapshot = ElementSnapshot(className: child.node.title, frame: frame)
            }
            let chainNode = ViewChainNode(
                title: child.node.title,
                depth: childrenDepth,
                isCustomNamed: child.node.isCustomNamed,
                isSelectedElement: false,
                snapshot: snapshot
            )
            nodes.append(chainNode)
            anchors[chainNode.id] = .swiftUI(
                hosting: hostingBox,
                path: child.path,
                elements: records
            )
        }
        return BuildResult(nodes: nodes, anchors: anchors)
    }

    /// 无法解析静态类型骨架时的回退链：根视图类型（父节点）+ 选中元素（当前节点）。
    /// 典型场景是 SwiftUI App 以自定义 `struct RootView: View` 作为根视图，
    /// 运行时类型名只暴露 struct 名，body 内部层级系统不公开。
    private func swiftUIFallbackResult(hosting: UIView, selected: ElementSnapshot, in window: UIWindow) -> BuildResult {
        let hostingSnapshot = scanner.snapshot(of: hosting, in: window)
        let rootInfo = rootTypeInfo(for: hosting)
        let rootTitle = rootInfo.title
        let rootCustom = rootInfo.isCustomNamed

        var nodes: [ViewChainNode] = []
        var anchors: [UUID: Anchor] = [:]
        let hostingBox = ViewBox(hosting)

        if rootTitle != selected.className {
            let rootNode = ViewChainNode(
                title: rootTitle,
                depth: 0,
                isCustomNamed: rootCustom,
                isSelectedElement: false,
                snapshot: hostingSnapshot.replacingClassName(rootTitle)
            )
            nodes.append(rootNode)
            anchors[rootNode.id] = .swiftUIRootFallback(hosting: hostingBox)
        }

        let leafNode = ViewChainNode(
            title: selected.className,
            depth: nodes.count,
            isCustomNamed: false,
            isSelectedElement: true,
            snapshot: selected
        )
        nodes.append(leafNode)
        anchors[leafNode.id] = .swiftUIElement(hosting: hostingBox, snapshot: selected)
        return BuildResult(nodes: nodes, anchors: anchors)
    }

    /// 自定义根视图 struct 作为当前节点：向下展开宿主视图上暴露的 accessibility 元素。
    private func swiftUIRootFallbackResult(hosting: UIView, in window: UIWindow) -> BuildResult {
        let hostingSnapshot = scanner.snapshot(of: hosting, in: window)
        let rootInfo = rootTypeInfo(for: hosting)
        let rootTitle = rootInfo.title
        let rootCustom = rootInfo.isCustomNamed

        let rootNode = ViewChainNode(
            title: rootTitle,
            depth: 0,
            isCustomNamed: rootCustom,
            isSelectedElement: true,
            snapshot: hostingSnapshot.replacingClassName(rootTitle)
        )
        var nodes = [rootNode]
        var anchors: [UUID: Anchor] = [rootNode.id: .swiftUIRootFallback(hosting: ViewBox(hosting))]

        let all = scanner.targets(in: window)
        let records = elementRecords(hosting: hosting, all: all)
        for record in records {
            let child = ViewChainNode(
                title: record.snapshot.className,
                depth: 1,
                isCustomNamed: false,
                isSelectedElement: false,
                snapshot: record.snapshot
            )
            nodes.append(child)
            anchors[child.id] = .swiftUIElement(hosting: ViewBox(hosting), snapshot: record.snapshot)
        }
        return BuildResult(nodes: nodes, anchors: anchors)
    }

    /// 叶子节点对应的原始元素快照（保留文字、字体等属性）。
    private func matchingRecordSnapshot(
        for node: ViewTypeSkeletonNode,
        frame: Rect?,
        records: [ElementRecord]
    ) -> ElementSnapshot? {
        guard let kind = node.kind, let frame else { return nil }
        return records.first { $0.kind == kind && $0.frame == frame }?.snapshot
    }
}
#endif
