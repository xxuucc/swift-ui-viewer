#if canImport(UIKit)
import SwiftUI
import ViewerCore

/// A/B 调试面板：开关默认 A，两个格式完全一致的信息列表，
/// 当 A / B 都有元素时追加相对信息（offset-origin-x/y、offset-x/y），
/// 最后一行提供「显示视图链」入口。
public struct ViewerPanelView: View {
    @ObservedObject public var model: ViewerPanelModel
    public let panelWidth: Double
    private let onDragBegan: (() -> Void)?
    private let onDragChanged: ((CGSize) -> Void)?
    private let onDragEnded: (() -> Void)?

    public init(
        model: ViewerPanelModel,
        panelWidth: Double = 280,
        onDragBegan: (() -> Void)? = nil,
        onDragChanged: ((CGSize) -> Void)? = nil,
        onDragEnded: (() -> Void)? = nil
    ) {
        self.model = model
        self.panelWidth = panelWidth
        self.onDragBegan = onDragBegan
        self.onDragChanged = onDragChanged
        self.onDragEnded = onDragEnded
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(alignment: .top, spacing: 6) {
                infoCard(for: .a)
                infoCard(for: .b)
            }
            relativeSection
            chainButton
        }
        .padding(10)
        .frame(width: panelWidth, alignment: .leading)
        .background(Color.black.opacity(0.88))
        .cornerRadius(10)
        .foregroundColor(.white)
    }

    // MARK: - 标题行（整行可直接拖动）

    private var header: some View {
        HStack(spacing: 4) {
            Text("SwiftUI Viewer")
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
            Spacer(minLength: 4)
            slotToggle
            resetButton
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
        .simultaneousGesture(headerDragGesture)
        .accessibilityIdentifier("SwiftUIViewMonitor.header")
    }

    /// 标题行直接拖动（不需要长按）：随时可以把面板挪开，方便点选面板下方的元素。
    private var headerDragGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                onDragBegan?()
                onDragChanged?(value.translation)
            }
            .onEnded { _ in
                onDragEnded?()
            }
    }

    private var slotToggle: some View {
        HStack(spacing: 2) {
            ForEach(Slot.allCases, id: \.self) { slot in
                Button {
                    model.setActiveSlot(slot)
                } label: {
                    Text(slot.rawValue)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 32)
                        .background(model.state.activeSlot == slot ? slotColor(slot) : Color.white.opacity(0.16))
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("SwiftUIViewMonitor.slot.\(slot.rawValue)")
            }
        }
    }

    private var resetButton: some View {
        Button {
            model.reset()
        } label: {
            Text("重置")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .frame(width: 46, height: 32)
                .background(Color.white.opacity(0.14))
                .cornerRadius(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("SwiftUIViewMonitor.reset")
    }

    // MARK: - A/B 信息列表

    private func infoCard(for slot: Slot) -> some View {
        let snapshot = model.state.snapshot(for: slot)
        let isActive = model.state.activeSlot == slot
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(slot.rawValue)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(slotColor(slot))
                Text(isActive ? "当前" : "")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.6))
                Spacer(minLength: 0)
            }
            Divider().background(Color.white.opacity(0.25))
            if snapshot == nil {
                Text("点击元素回显到 \(slot.rawValue)")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.top, 2)
            } else {
                InfoRowList(rows: ElementInfoFormatter.rows(for: snapshot))
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isActive ? slotColor(slot).opacity(0.9) : Color.white.opacity(0.2), lineWidth: isActive ? 1.5 : 1)
        )
        .accessibilityIdentifier("SwiftUIViewMonitor.list.\(slot.rawValue)")
    }

    /// A 红 / B 蓝：与画布上的选中描边颜色保持一致。
    private func slotColor(_ slot: Slot) -> Color {
        slot == .a ? Color.red : Color.blue
    }

    @ViewBuilder
    private var relativeSection: some View {
        if let offset = model.state.relativeOffset {
            VStack(alignment: .leading, spacing: 4) {
                Divider().background(Color.white.opacity(0.25))
                Text(relativeTitle)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.yellow)
                InfoRowList(rows: ElementInfoFormatter.relativeRows(for: offset))
            }
            .accessibilityIdentifier("SwiftUIViewMonitor.relativeInfo")
        } else {
            Text("选中 A 与 B 后显示相对信息")
                .font(.system(size: 9))
                .foregroundColor(.white.opacity(0.5))
        }
    }

    private var relativeTitle: String {
        model.state.direction == .bRelativeToA ? "相对信息 (B - A)" : "相对信息 (A - B)"
    }

    // MARK: - 视图链入口（最后一行）

    private var chainButton: some View {
        let enabled = model.canShowChain
        return Button {
            model.toggleChain()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 10, weight: .semibold))
                Text(model.chainVisible ? "收起视图链" : "显示视图链")
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                Image(systemName: model.chainVisible ? "chevron.down" : "chevron.up")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundColor(.white.opacity(enabled ? 0.92 : 0.35))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(Color.white.opacity(enabled ? 0.12 : 0.05))
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier("SwiftUIViewMonitor.viewChain")
    }
}

/// A / B 两个列表与相对信息共用的行渲染器，保证格式一致。
private struct InfoRowList: View {
    let rows: [InfoRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(rows, id: \.title) { row in
                HStack(alignment: .top, spacing: 2) {
                    Text(row.title)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(row.value)
                        .font(.system(size: 9, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }
}
#endif
