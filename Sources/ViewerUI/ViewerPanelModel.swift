#if canImport(UIKit)
import Combine
import ViewerCore

/// 面板展示状态。同时充当 SelectionSource 的 SelectionSink。
@MainActor
public final class ViewerPanelModel: ObservableObject, SelectionSink {
    @Published public private(set) var state: SelectionState
    /// 视图链列表是否展开。
    @Published public private(set) var chainVisible = false
    /// 当前视图链节点（祖先 → 选中元素 → 直接子元素）。
    @Published public private(set) var chainNodes: [ViewChainNode] = []
    /// 待确认选中的视图链节点（点击节点后先框选并询问，确认后才成为新节点）。
    @Published public private(set) var pendingChainSelection: ViewChainNode?

    /// 由门面注入：根据选中元素构建视图链（桥接层实现）。
    public var chainProvider: ((ElementSnapshot) -> [ViewChainNode])?
    /// 由门面注入：以视图链节点为锚点重新居中构建视图链（桥接层实现）。
    public var chainNodeProvider: ((ViewChainNode) -> [ViewChainNode])?
    /// 重置时回调：通知选择源清除上游选中态。
    public var onReset: (() -> Void)?

    /// 状态变化回调（面板宿主据此更新高亮框与高度）。
    public var onStateChange: ((SelectionState) -> Void)?
    /// 视图链显隐 / 内容 / 待确认节点变化回调。
    public var onChainChange: ((Bool, [ViewChainNode]) -> Void)?
    /// 待确认节点变化回调（面板宿主据此更新候选框选区域）。
    public var onCandidateChange: ((ViewChainNode?) -> Void)?

    public init(configuration: SwiftUIViewMonitorConfiguration = .default) {
        var initial = SelectionState()
        initial.direction = configuration.direction
        self.state = initial
    }

    public func receive(_ event: SelectionEvent) {
        state.select(event.snapshot)
        notifyStateChange()
    }

    public func setActiveSlot(_ slot: Slot) {
        state.activeSlot = slot
        notifyStateChange()
    }

    public func clear(_ slot: Slot) {
        state.clear(slot)
        notifyStateChange()
        if chainVisible && chainRootSnapshot == nil {
            hideChain()
        }
    }

    /// 重置：A/B 都为空，回到未选中任何视图元素的状态（同时清除上游选中态）。
    public func reset() {
        state.reset()
        pendingChainSelection = nil
        onCandidateChange?(nil)
        notifyStateChange()
        hideChain()
        onReset?()
    }

    // MARK: - 视图链

    /// 打开视图链时的中心元素：最近一次选中的元素，缺失时退回当前槽位。
    public var chainRootSnapshot: ElementSnapshot? {
        state.latestSnapshot
            ?? state.snapshot(for: state.activeSlot)
            ?? state.slotA
            ?? state.slotB
    }

    /// 默认定位（滚动到居中）的节点下标：当前选中元素所在行。
    public var chainSelectedIndex: Int? {
        chainNodes.firstIndex(where: \.isSelectedElement)
    }

    public var canShowChain: Bool {
        chainRootSnapshot != nil
    }

    public func toggleChain() {
        if chainVisible {
            hideChain()
        } else {
            showChain()
        }
    }

    public func showChain() {
        guard let root = chainRootSnapshot else { return }
        pendingChainSelection = nil
        onCandidateChange?(nil)
        let nodes = chainProvider?(root) ?? []
        if nodes.isEmpty {
            chainNodes = [
                ViewChainNode(
                    title: root.className,
                    depth: 0,
                    isCustomNamed: false,
                    isSelectedElement: true,
                    snapshot: root
                )
            ]
        } else {
            chainNodes = nodes
        }
        chainVisible = true
        onChainChange?(chainVisible, chainNodes)
    }

    public func hideChain() {
        let hadPending = pendingChainSelection != nil
        pendingChainSelection = nil
        if hadPending {
            onCandidateChange?(nil)
        }
        guard chainVisible else { return }
        chainVisible = false
        onChainChange?(chainVisible, chainNodes)
    }

    /// 点击视图链节点：先框选该元素并给出「是否选中该元素」提示，确认后才变为新节点。
    public func requestChainSelection(_ node: ViewChainNode) {
        guard chainVisible else { return }
        guard !node.isSelectedElement else { return }
        pendingChainSelection = node
        onCandidateChange?(node)
        onChainChange?(chainVisible, chainNodes)
    }

    /// 取消待确认节点，保持当前选中元素不变。
    public func cancelChainSelection() {
        guard pendingChainSelection != nil else { return }
        pendingChainSelection = nil
        onCandidateChange?(nil)
        onChainChange?(chainVisible, chainNodes)
    }

    /// 确认选中：该节点成为最新选中元素（回显到当前 A/B 槽位），
    /// 视图链以该节点为中心重新构建（默认定位到新的当前节点）。
    public func confirmChainSelection() {
        guard let node = pendingChainSelection else { return }
        pendingChainSelection = nil
        onCandidateChange?(nil)
        state.select(node.snapshot)
        let rebuilt = chainNodeProvider?(node) ?? []
        if !rebuilt.isEmpty {
            chainNodes = rebuilt
        }
        chainVisible = true
        notifyStateChange()
        onChainChange?(chainVisible, chainNodes)
    }

    private func notifyStateChange() {
        onStateChange?(state)
    }
}
#endif
