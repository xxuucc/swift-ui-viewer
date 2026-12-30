import Foundation

/// 视图链中的一个节点：从最上层祖先到当前选中元素。
/// 点选任意节点都会把该节点对应的元素作为最新选中元素回显到当前 A/B 槽位。
public struct ViewChainNode: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// 展示名：自定义类 / struct 显示其名称，匿名类型显示类型名（如 VStack / Text / UILabel）。
    public let title: String
    /// 缩进层级，根节点为 0。
    public let depth: Int
    /// 是否用户自定义类型（自定义 UIView 子类、自定义 SwiftUI View struct）。
    public let isCustomNamed: Bool
    /// 是否就是打开视图链时的那个元素。
    public let isSelectedElement: Bool
    /// 点选该节点后回显到 A/B 列表的快照；容器节点的 frame 为子元素并集。
    public let snapshot: ElementSnapshot

    public init(
        id: UUID = UUID(),
        title: String,
        depth: Int,
        isCustomNamed: Bool,
        isSelectedElement: Bool,
        snapshot: ElementSnapshot
    ) {
        self.id = id
        self.title = title
        self.depth = depth
        self.isCustomNamed = isCustomNamed
        self.isSelectedElement = isSelectedElement
        self.snapshot = snapshot
    }
}
