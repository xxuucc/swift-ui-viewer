/// 反修饰后的 SwiftUI 视图类型树节点。
///
/// `_UIHostingView` 的运行时类型名携带根视图的泛型参数，例如：
/// `SwiftUI._UIHostingView<SwiftUI.ModifiedContent<SwiftUI.VStack<SwiftUI.TupleView<(SwiftUI.Text, SwiftUI.Button<SwiftUI.Text>)>>, SwiftUI._PaddingLayout>>`
/// 解析后即可在不调用任何私有 API 的情况下还原 SwiftUI 视图的静态层级。
public struct ViewTypeNode: Sendable, Equatable {
    public let module: String?
    public let name: String
    /// `Name<A, B>` 的泛型参数。
    public let genericArguments: [ViewTypeNode]
    /// 元组类型 `(A, B)` 的元素；普通命名类型为空。
    public let tupleElements: [ViewTypeNode]

    public init(
        module: String? = nil,
        name: String,
        genericArguments: [ViewTypeNode] = [],
        tupleElements: [ViewTypeNode] = []
    ) {
        self.module = module
        self.name = name
        self.genericArguments = genericArguments
        self.tupleElements = tupleElements
    }

    public var qualifiedName: String {
        module.map { "\($0).\(name)" } ?? name
    }
}

/// 解析 `swift-demangle` 风格的 Swift 类型名字符串。
public enum ViewTypeNameParser {
    /// 解析失败返回 nil，调用方回退到简化视图链。
    public static func parse(_ source: String) -> ViewTypeNode? {
        var parser = Parser(source: source)
        guard let node = parser.parseType(), parser.isAtEnd else { return nil }
        return node
    }

    private struct Parser {
        let characters: [Character]
        var index = 0

        init(source: String) {
            characters = Array(source)
        }

        var isAtEnd: Bool { index >= characters.count }

        private func peek() -> Character? {
            index < characters.count ? characters[index] : nil
        }

        private mutating func skipSpaces() {
            while let c = peek(), c == " " || c == "\n" || c == "\t" { index += 1 }
        }

        mutating func parseType() -> ViewTypeNode? {
            skipSpaces()
            guard let c = peek() else { return nil }
            if c == "(" {
                return parseTuple()
            }
            return parseNamed()
        }

        private mutating func parseTuple() -> ViewTypeNode? {
            guard peek() == "(" else { return nil }
            index += 1
            var elements: [ViewTypeNode] = []
            skipSpaces()
            if peek() == ")" {
                index += 1
                return ViewTypeNode(name: "()", tupleElements: [])
            }
            while true {
                guard let element = parseType() else { return nil }
                elements.append(element)
                skipSpaces()
                guard let c = peek() else { return nil }
                if c == "," {
                    index += 1
                    continue
                }
                if c == ")" {
                    index += 1
                    break
                }
                return nil
            }
            return ViewTypeNode(name: "()", tupleElements: elements)
        }

        private mutating func parseNamed() -> ViewTypeNode? {
            var components: [String] = []
            while true {
                guard let identifier = parseIdentifier() else { return nil }
                components.append(identifier)
                skipSpaces()
                if peek() == "." {
                    index += 1
                    skipSpaces()
                    continue
                }
                break
            }
            var genericArguments: [ViewTypeNode] = []
            if peek() == "<" {
                index += 1
                while true {
                    guard let argument = parseType() else { return nil }
                    genericArguments.append(argument)
                    skipSpaces()
                    guard let c = peek() else { return nil }
                    if c == "," {
                        index += 1
                        continue
                    }
                    if c == ">" {
                        index += 1
                        break
                    }
                    return nil
                }
            }
            let name = components.joined(separator: ".")
            if components.count > 1 {
                return ViewTypeNode(
                    module: components.first,
                    name: components.dropFirst().joined(separator: "."),
                    genericArguments: genericArguments
                )
            }
            return ViewTypeNode(module: nil, name: name, genericArguments: genericArguments)
        }

        private mutating func parseIdentifier() -> String? {
            skipSpaces()
            var result = ""
            while let c = peek() {
                if c.isLetter || c.isNumber || c == "_" || c == "$" {
                    result.append(c)
                    index += 1
                } else {
                    break
                }
            }
            return result.isEmpty ? nil : result
        }
    }
}

/// SwiftUI 视图类型骨架节点：去掉透明包装类型后的可展示层级。
public struct ViewTypeSkeletonNode: Sendable, Equatable {
    public let title: String
    /// 可作为 accessibility 元素的叶子类型映射出的种类（Text / Button / Image …）；
    /// 容器与自定义类型为 nil。
    public let kind: String?
    public let isCustomNamed: Bool
    public let children: [ViewTypeSkeletonNode]

    public init(title: String, kind: String?, isCustomNamed: Bool, children: [ViewTypeSkeletonNode] = []) {
        self.title = title
        self.kind = kind
        self.isCustomNamed = isCustomNamed
        self.children = children
    }
}

/// 把 SwiftUI 运行时的嵌套泛型类型还原为可展示的视图链骨架。
public enum ViewTypeSkeletonBuilder {
    /// 系统模块的视图类型不视为「自定义名称」。
    public static let systemModules: Set<String> = [
        "SwiftUI", "Swift", "Foundation", "CoreGraphics", "CoreFoundation",
        "QuartzCore", "UIKit", "Combine", "os", "Darwin", "CoreLocation",
        "MapKit", "AVKit", "AVFoundation", "WebKit", "SafariServices",
        "PhotosUI", "MessageUI", "StoreKit", "CoreData", "CloudKit",
    ]

    private static let containerTypes: Set<String> = [
        "VStack", "HStack", "ZStack", "LazyVStack", "LazyHStack", "LazyZStack",
        "Grid", "GridRow", "LazyVGrid", "LazyHGrid", "ScrollView", "List", "Form",
        "Section", "NavigationStack", "NavigationView", "NavigationSplitView",
        "TabView", "GeometryReader", "ForEach", "ViewThatFits", "ScrollViewReader",
        "PinnedScrollableViews", "Canvas", "TimelineView",
    ]

    private static let transparentTypes: Set<String> = [
        "ModifiedContent", "TupleView", "_ConditionalContent", "Group", "AnyView",
        "EmptyView", "Optional", "EquatableView", "_UnaryViewAdaptor",
    ]

    /// 元素类型 → 与 ElementScanner 对齐的 accessibility kind。
    private static let elementKinds: [String: String] = [
        "Text": "Text",
        "Button": "Button",
        "Image": "Image",
        "Label": "Text",
        "Link": "Button",
        "NavigationLink": "Button",
        "Menu": "Button",
        "Toggle": "Button",
        "Picker": "Button",
        "Slider": "Button",
        "Stepper": "Button",
        "ColorPicker": "Button",
        "DatePicker": "Button",
        "TextField": "Text",
        "SecureField": "Text",
    ]

    /// 解析 hosting view 类型名（如 `SwiftUI._UIHostingView<ProbeApp.RootView>`）中的根视图类型。
    public static func hostingRootType(fromTypeName typeName: String) -> ViewTypeNode? {
        guard let node = ViewTypeNameParser.parse(typeName) else { return nil }
        if node.name.contains("HostingView"), let root = node.genericArguments.first {
            return root
        }
        return node
    }

    public static func skeleton(from root: ViewTypeNode) -> [ViewTypeSkeletonNode] {
        flatten(root).nodes
    }

    /// 仅用于展示的根名称（例如 UIKit 视图链里遇到宿主视图时替换 `_UIHostingView<...>`）。
    public static func rootDisplayTitle(fromTypeName typeName: String) -> String? {
        guard let root = hostingRootType(fromTypeName: typeName) else { return nil }
        let nodes = skeleton(from: root)
        return nodes.first?.title ?? root.name
    }

    private static func flatten(_ node: ViewTypeNode) -> (nodes: [ViewTypeSkeletonNode], consumedAll: Bool) {
        // 元组：直接展开元素
        if node.name == "()" {
            let children = node.tupleElements.flatMap { flatten($0).nodes }
            return (children, false)
        }
        let module = node.module
        if let module, systemModules.contains(module) == false {
            // 自定义 struct / class：显示其名称，不展开内部实现
            return ([ViewTypeSkeletonNode(title: node.name, kind: nil, isCustomNamed: true)], false)
        }
        if let module, module == "Swift" || module == "Foundation" || module == "CoreGraphics" || module == "Combine" {
            // 泛型里的非视图参数（Range、Int、String…）不展示
            return ([], false)
        }
        let name = node.name
        if let kind = elementKinds[name] {
            return ([ViewTypeSkeletonNode(title: name, kind: kind, isCustomNamed: false)], false)
        }
        if transparentTypes.contains(name) || name.hasPrefix("_") {
            // 透明包装：只展开内容参数
            let args: [ViewTypeNode]
            if name == "ModifiedContent" {
                args = Array(node.genericArguments.prefix(1))
            } else {
                args = node.genericArguments
            }
            let children = args.flatMap { flatten($0).nodes }
            return (children, false)
        }
        if containerTypes.contains(name) {
            let args: [ViewTypeNode]
            if name == "ForEach" {
                args = node.genericArguments.last.map { [$0] } ?? []
            } else {
                args = node.genericArguments
            }
            let children = args.flatMap { flatten($0).nodes }
            return ([ViewTypeSkeletonNode(title: name, kind: nil, isCustomNamed: false, children: children)], false)
        }
        // 其余 SwiftUI 类型：不展示自身，尽量展开其内容参数
        let children = node.genericArguments.flatMap { flatten($0).nodes }
        return (children, false)
    }
}

/// 把骨架节点与 accessibility 元素按顺序配对，得到选中元素在视图树中的路径，
/// 以及目标节点下一层的直接子节点（用于「视图链」向上到根、向下到直接子元素）。
public enum ViewTypeChainMatcher {
    public struct Element: Sendable, Equatable {
        public let kind: String
        public let frame: Rect

        public init(kind: String, frame: Rect) {
            self.kind = kind
            self.frame = frame
        }
    }

    /// 骨架中的一个节点及其解析结果。
    public struct NodeInfo: Sendable, Equatable {
        public let node: ViewTypeSkeletonNode
        /// 从骨架根开始的索引路径。
        public let path: [Int]
        /// 容器为后代元素的并集，叶子为自身元素 frame；无法配对时为 nil。
        public let frame: Rect?
        /// 叶子节点配对到的 accessibility 元素下标（容器为 nil）。
        public let elementIndex: Int?

        public init(node: ViewTypeSkeletonNode, path: [Int], frame: Rect?, elementIndex: Int?) {
            self.node = node
            self.path = path
            self.frame = frame
            self.elementIndex = elementIndex
        }
    }

    public struct Match: Sendable, Equatable {
        /// 根 → 目标节点的路径（包含容器与目标自身）。
        public let path: [ViewTypeSkeletonNode]
        /// 路径上每个节点对应的索引路径与解析出的 frame。
        public let pathIndices: [[Int]]
        public let frames: [Rect?]
        /// 目标节点下一层的直接子节点。
        public let children: [NodeInfo]

        public init(
            path: [ViewTypeSkeletonNode],
            pathIndices: [[Int]],
            frames: [Rect?],
            children: [NodeInfo]
        ) {
            self.path = path
            self.pathIndices = pathIndices
            self.frames = frames
            self.children = children
        }
    }

    private struct LeafMapping {
        let leaves: [(path: [Int], kind: String)]
        let leafToElement: [Int: Int]
        let elementToLeaf: [Int: Int]
    }

    /// 选中元素无法配对时返回 nil，由调用方走简化回退链。
    public static func match(
        skeleton: [ViewTypeSkeletonNode],
        elements: [Element],
        selectedElementIndex: Int
    ) -> Match? {
        guard elements.indices.contains(selectedElementIndex) else { return nil }
        let mapping = leafMapping(skeleton: skeleton, elements: elements)
        guard let targetLeaf = mapping.elementToLeaf[selectedElementIndex] else { return nil }
        let targetPath = mapping.leaves[targetLeaf].path
        return resolve(skeleton: skeleton, elements: elements, path: targetPath, mapping: mapping)
    }

    /// 以骨架中的任意节点（容器或叶子）为目标解析路径与直接子节点。
    public static func resolve(
        skeleton: [ViewTypeSkeletonNode],
        elements: [Element],
        path: [Int]
    ) -> Match? {
        let mapping = leafMapping(skeleton: skeleton, elements: elements)
        return resolve(skeleton: skeleton, elements: elements, path: path, mapping: mapping)
    }

    // MARK: - 内部实现

    private static func leafMapping(skeleton: [ViewTypeSkeletonNode], elements: [Element]) -> LeafMapping {
        var leaves: [(path: [Int], kind: String)] = []
        func collect(_ nodes: [ViewTypeSkeletonNode], prefix: [Int]) {
            for (index, node) in nodes.enumerated() {
                let path = prefix + [index]
                if let kind = node.kind {
                    leaves.append((path, kind))
                } else if !node.children.isEmpty {
                    collect(node.children, prefix: path)
                }
            }
        }
        collect(skeleton, prefix: [])

        // 按顺序贪心配对：叶子按 kind 匹配后续最近的同名元素
        var leafToElement: [Int: Int] = [:]
        var elementToLeaf: [Int: Int] = [:]
        var cursor = 0
        for (leafIndex, leaf) in leaves.enumerated() {
            var probe = cursor
            var matched: Int?
            while probe < elements.count {
                if elements[probe].kind == leaf.kind {
                    matched = probe
                    break
                }
                probe += 1
            }
            if let matched {
                leafToElement[leafIndex] = matched
                elementToLeaf[matched] = leafIndex
                cursor = matched + 1
            }
        }
        return LeafMapping(leaves: leaves, leafToElement: leafToElement, elementToLeaf: elementToLeaf)
    }

    private static func resolve(
        skeleton: [ViewTypeSkeletonNode],
        elements: [Element],
        path: [Int],
        mapping: LeafMapping
    ) -> Match? {
        guard !path.isEmpty else { return nil }
        var pathNodes: [ViewTypeSkeletonNode] = []
        var pathIndices: [[Int]] = []
        var frames: [Rect?] = []
        var current = skeleton
        var prefix: [Int] = []
        var targetNode: ViewTypeSkeletonNode?
        for index in path {
            guard current.indices.contains(index) else { return nil }
            let node = current[index]
            prefix.append(index)
            pathNodes.append(node)
            pathIndices.append(prefix)
            frames.append(unionFrame(forPath: prefix, mapping: mapping, elements: elements))
            targetNode = node
            current = node.children
        }
        guard let targetNode else { return nil }

        var children: [NodeInfo] = []
        for (childIndex, child) in targetNode.children.enumerated() {
            let childPath = path + [childIndex]
            guard let frame = unionFrame(forPath: childPath, mapping: mapping, elements: elements) else { continue }
            children.append(NodeInfo(
                node: child,
                path: childPath,
                frame: frame,
                elementIndex: leafElementIndex(forPath: childPath, mapping: mapping)
            ))
        }
        return Match(path: pathNodes, pathIndices: pathIndices, frames: frames, children: children)
    }

    /// 节点路径下所有已配对元素 frame 的并集；叶子节点即其自身元素 frame。
    private static func unionFrame(forPath path: [Int], mapping: LeafMapping, elements: [Element]) -> Rect? {
        var union: Rect?
        for (leafIndex, leaf) in mapping.leaves.enumerated() {
            guard leaf.path.count >= path.count,
                  Array(leaf.path.prefix(path.count)) == path,
                  let elementIndex = mapping.leafToElement[leafIndex] else { continue }
            let frame = elements[elementIndex].frame
            if let current = union {
                let minX = min(current.minX, frame.minX)
                let minY = min(current.minY, frame.minY)
                let maxX = max(current.maxX, frame.maxX)
                let maxY = max(current.maxY, frame.maxY)
                union = Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            } else {
                union = frame
            }
        }
        return union
    }

    private static func leafElementIndex(forPath path: [Int], mapping: LeafMapping) -> Int? {
        for (leafIndex, leaf) in mapping.leaves.enumerated() where leaf.path == path {
            return mapping.leafToElement[leafIndex]
        }
        return nil
    }
}
