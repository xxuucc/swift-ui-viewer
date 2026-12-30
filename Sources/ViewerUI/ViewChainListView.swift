#if canImport(UIKit)
import SwiftUI
import ViewerCore

/// 视图链浮动列表：
/// - 以当前选中元素为中心：向上是父节点一直到根视图，向下是它的直接子元素；
/// - 默认滚动定位到当前选中元素所在行；
/// - 点击节点先框选对应区域并询问「是否选中该元素」，确认后成为新节点；
/// - 点击任意非列表区域（由面板宿主的透明遮罩承接）收起列表。
public struct ViewChainListView: View {
    @ObservedObject public var model: ViewerPanelModel
    public let listWidth: Double

    public init(model: ViewerPanelModel, listWidth: Double = 230) {
        self.model = model
        self.listWidth = listWidth
    }

    private var rowCount: Int {
        max(model.chainNodes.count, 1)
    }

    private var scrollHeight: Double {
        let content = Double(rowCount) * 32 + 6
        return min(max(content, 52), 240)
    }

    private var selectedIndex: Int? {
        model.chainSelectedIndex
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("视图链")
                    .font(.system(size: 11, weight: .bold))
                Spacer(minLength: 0)
                Text("\(model.chainNodes.count) 项")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.55))
            }
            Divider().background(Color.white.opacity(0.25))
            if model.chainNodes.isEmpty {
                Text("暂无视图链")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.55))
                    .frame(height: scrollHeight, alignment: .center)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(model.chainNodes) { node in
                                row(for: node)
                                    .id(node.id)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(height: scrollHeight)
                    .onAppear {
                        scrollToSelected(proxy, animated: false)
                    }
                    .onChange(of: model.chainNodes.map(\.id)) { _ in
                        DispatchQueue.main.async {
                            scrollToSelected(proxy, animated: true)
                        }
                    }
                }
            }
            if let pending = model.pendingChainSelection {
                confirmationBar(for: pending)
            }
            Text("点选节点后确认切换 · 点击其他区域收起")
                .font(.system(size: 8))
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1)
        }
        .padding(8)
        .frame(width: listWidth, alignment: .leading)
        .background(Color.black.opacity(0.88))
        .cornerRadius(10)
        .foregroundColor(.white)
    }

    // MARK: - 默认定位到当前选中元素

    private func scrollToSelected(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let selected = model.chainNodes.first(where: \.isSelectedElement) else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.18)) {
                proxy.scrollTo(selected.id, anchor: .center)
            }
        } else {
            proxy.scrollTo(selected.id, anchor: .center)
        }
    }

    // MARK: - 行

    private func row(for node: ViewChainNode) -> some View {
        let relation = relation(of: node)
        let isPending = model.pendingChainSelection?.id == node.id
        return Button {
            model.requestChainSelection(node)
        } label: {
            HStack(spacing: 5) {
                Color.clear.frame(width: min(Double(node.depth) * 10, 80), height: 1)
                Image(systemName: iconName(for: node, relation: relation))
                    .font(.system(size: 9))
                    .foregroundColor(iconColor(for: node, relation: relation))
                    .frame(width: 12)
                Text(node.title)
                    .font(.system(size: 10, weight: node.isCustomNamed || node.isSelectedElement ? .bold : .regular, design: .monospaced))
                    .foregroundColor(node.isSelectedElement ? .yellow : .white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 2)
                if node.isSelectedElement {
                    Text("当前")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundColor(.yellow)
                } else {
                    Text(dimensions(of: node))
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundColor(.white.opacity(0.45))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(rowBackground(node: node, isPending: isPending))
            .cornerRadius(5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("SwiftUIViewMonitor.chain.row")
    }

    private func rowBackground(node: ViewChainNode, isPending: Bool) -> Color {
        if isPending { return Color.orange.opacity(0.35) }
        if node.isSelectedElement { return Color.white.opacity(0.14) }
        return Color.clear
    }

    private enum Relation {
        case ancestor, selected, child
    }

    private func relation(of node: ViewChainNode) -> Relation {
        if node.isSelectedElement { return .selected }
        if let selectedIndex, let index = model.chainNodes.firstIndex(where: { $0.id == node.id }), index < selectedIndex {
            return .ancestor
        }
        return .child
    }

    private func iconName(for node: ViewChainNode, relation: Relation) -> String {
        switch relation {
        case .selected: return "scope"
        case .ancestor: return node.isCustomNamed ? "shippingbox.fill" : "square.stack.3d.up"
        case .child: return node.isCustomNamed ? "shippingbox.fill" : "arrow.turn.down.right"
        }
    }

    private func iconColor(for node: ViewChainNode, relation: Relation) -> Color {
        switch relation {
        case .selected: return .yellow
        case .ancestor: return node.isCustomNamed ? .cyan : .white.opacity(0.55)
        case .child: return node.isCustomNamed ? .cyan.opacity(0.85) : .white.opacity(0.5)
        }
    }

    private func dimensions(of node: ViewChainNode) -> String {
        let frame = node.snapshot.frame
        return "\(ElementInfoFormatter.format(frame.size.width))×\(ElementInfoFormatter.format(frame.size.height))"
    }

    // MARK: - 确认提示

    private func confirmationBar(for node: ViewChainNode) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 9))
                    .foregroundColor(.orange)
                Text("是否选中 \(node.title)？")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.orange)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 6) {
                Button {
                    model.cancelChainSelection()
                } label: {
                    Text("取消")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(Color.white.opacity(0.16))
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("SwiftUIViewMonitor.chain.cancel")

                Button {
                    model.confirmChainSelection()
                } label: {
                    Text("确认")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(Color.orange)
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("SwiftUIViewMonitor.chain.confirm")
            }
        }
        .padding(6)
        .background(Color.orange.opacity(0.14))
        .cornerRadius(6)
        .accessibilityIdentifier("SwiftUIViewMonitor.chain.confirmBar")
    }
}
#endif
