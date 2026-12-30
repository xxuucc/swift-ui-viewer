import Testing
@testable import ViewerCore

@Suite("SwiftUI 视图类型层级还原")
struct ViewTypeIntrospectionTests {
    @Test("解析 _UIHostingView 泛型参数并去掉透明包装")
    func parsesHostingViewRootAndSkeleton() throws {
        let typeName = "SwiftUI._UIHostingView<SwiftUI.ModifiedContent<SwiftUI.VStack<SwiftUI.TupleView<(SwiftUI.Text, SwiftUI.Button<SwiftUI.Text>)>>, SwiftUI._PaddingLayout>>"
        let root = try #require(ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: typeName))
        let skeleton = ViewTypeSkeletonBuilder.skeleton(from: root)
        #expect(skeleton.count == 1)
        let vstack = try #require(skeleton.first)
        #expect(vstack.title == "VStack")
        #expect(vstack.children.map(\.title) == ["Text", "Button"])
        #expect(vstack.children.map(\.kind) == ["Text", "Button"])
        #expect(vstack.isCustomNamed == false)
    }

    @Test("自定义根视图 struct 标记为自定义名称")
    func customRootStruct() throws {
        let root = try #require(ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: "SwiftUI._UIHostingView<ProbeApp.ProbeRootView>"))
        let skeleton = ViewTypeSkeletonBuilder.skeleton(from: root)
        #expect(skeleton.first?.title == "ProbeRootView")
        #expect(skeleton.first?.isCustomNamed == true)
        #expect(skeleton.first?.kind == nil)
    }

    @Test("嵌套容器与元素按顺序配对，容器框取子元素并集")
    func matchesNestedHierarchy() throws {
        let typeName = "SwiftUI._UIHostingView<SwiftUI.VStack<SwiftUI.TupleView<(SwiftUI.Text, SwiftUI.HStack<SwiftUI.TupleView<(SwiftUI.Image, SwiftUI.Text)>>)>>>"
        let root = try #require(ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: typeName))
        let skeleton = ViewTypeSkeletonBuilder.skeleton(from: root)
        let elements: [ViewTypeChainMatcher.Element] = [
            .init(kind: "Text", frame: Rect(x: 10, y: 10, width: 100, height: 20)),
            .init(kind: "Image", frame: Rect(x: 10, y: 40, width: 20, height: 20)),
            .init(kind: "Text", frame: Rect(x: 40, y: 40, width: 60, height: 20)),
        ]
        let match = try #require(ViewTypeChainMatcher.match(skeleton: skeleton, elements: elements, selectedElementIndex: 2))
        #expect(match.path.map(\.title) == ["VStack", "HStack", "Text"])
        #expect(match.frames[0] == Rect(x: 10, y: 10, width: 100, height: 50))
        #expect(match.frames[1] == Rect(x: 10, y: 40, width: 90, height: 20))
        #expect(match.frames[2] == elements[2].frame)
    }

    @Test("匹配结果包含直接子节点，容器节点可单独解析")
    func matchIncludesDirectChildrenAndResolvePath() throws {
        let typeName = "SwiftUI._UIHostingView<SwiftUI.VStack<SwiftUI.TupleView<(SwiftUI.Text, SwiftUI.HStack<SwiftUI.TupleView<(SwiftUI.Image, SwiftUI.Text)>>)>>>"
        let root = try #require(ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: typeName))
        let skeleton = ViewTypeSkeletonBuilder.skeleton(from: root)
        let elements: [ViewTypeChainMatcher.Element] = [
            .init(kind: "Text", frame: Rect(x: 10, y: 10, width: 100, height: 20)),
            .init(kind: "Image", frame: Rect(x: 10, y: 40, width: 20, height: 20)),
            .init(kind: "Text", frame: Rect(x: 40, y: 40, width: 60, height: 20)),
        ]
        let match = try #require(ViewTypeChainMatcher.match(skeleton: skeleton, elements: elements, selectedElementIndex: 2))
        #expect(match.pathIndices == [[0], [0, 1], [0, 1, 1]])
        // 目标 Text 无子节点；向上解析容器节点。
        #expect(match.children.isEmpty)

        let hstackMatch = try #require(ViewTypeChainMatcher.resolve(skeleton: skeleton, elements: elements, path: [0, 1]))
        #expect(hstackMatch.path.map(\.title) == ["VStack", "HStack"])
        #expect(hstackMatch.children.map(\.node.title) == ["Image", "Text"])
        #expect(hstackMatch.children.map(\.path) == [[0, 1, 0], [0, 1, 1]])
        #expect(hstackMatch.children.map(\.frame) == [elements[1].frame, elements[2].frame])
        #expect(hstackMatch.children.map(\.elementIndex) == [1, 2])

        let rootMatch = try #require(ViewTypeChainMatcher.resolve(skeleton: skeleton, elements: elements, path: [0]))
        #expect(rootMatch.path.map(\.title) == ["VStack"])
        #expect(rootMatch.children.map(\.node.title) == ["Text", "HStack"])
        #expect(rootMatch.children.first?.frame == elements[0].frame)
        #expect(rootMatch.children.last?.frame == Rect(x: 10, y: 40, width: 90, height: 20))
        #expect(rootMatch.children.last?.elementIndex == nil)
        // 非法路径返回 nil。
        #expect(ViewTypeChainMatcher.resolve(skeleton: skeleton, elements: elements, path: [0, 9]) == nil)
    }

    @Test("元素无法配对时返回 nil，由调用方回退简化链")
    func unmatchedReturnsNil() throws {
        let root = try #require(ViewTypeSkeletonBuilder.hostingRootType(fromTypeName: "SwiftUI._UIHostingView<ProbeApp.ProbeRootView>"))
        let skeleton = ViewTypeSkeletonBuilder.skeleton(from: root)
        let match = ViewTypeChainMatcher.match(
            skeleton: skeleton,
            elements: [.init(kind: "Text", frame: Rect(x: 0, y: 0, width: 10, height: 10))],
            selectedElementIndex: 0
        )
        #expect(match == nil)
    }

    @Test("非法类型名解析失败返回 nil")
    func invalidTypeNameReturnsNil() {
        #expect(ViewTypeNameParser.parse("SwiftUI.VStack<SwiftUI.Text") == nil)
        #expect(ViewTypeNameParser.parse("") == nil)
    }

    @Test("解析带嵌套泛型的类型名")
    func parsesNestedGenerics() throws {
        let node = try #require(ViewTypeNameParser.parse("SwiftUI.Button<SwiftUI.Text>"))
        #expect(node.module == "SwiftUI")
        #expect(node.name == "Button")
        #expect(node.genericArguments.first?.name == "Text")
    }
}

@Suite("视图链与最近选中元素状态")
struct ViewChainStateTests {
    @Test("选择更新 latestSlot，切换开关不改变最近选中元素")
    func tracksLatestSelection() {
        var state = SelectionState()
        let a = ElementSnapshot(className: "UILabel", frame: Rect(x: 0, y: 0, width: 10, height: 10))
        let b = ElementSnapshot(className: "UIButton", frame: Rect(x: 20, y: 0, width: 10, height: 10))
        state.select(a)
        #expect(state.latestSlot == .a)
        #expect(state.latestSnapshot == a)
        state.activeSlot = .b
        #expect(state.latestSnapshot == a)
        state.select(b)
        #expect(state.latestSlot == .b)
        #expect(state.latestSnapshot == b)
        state.clear(.b)
        #expect(state.latestSnapshot == nil)
        state.reset()
        #expect(state.latestSlot == nil)
    }
}
