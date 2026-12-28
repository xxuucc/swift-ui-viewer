#if canImport(UIKit)
import SwiftUI
import ViewerCore

/// A/B 调试面板：开关默认 A，两个格式完全一致的信息列表，
/// 当 A / B 都有元素时追加相对信息（offset-origin-x/y、offset-x/y）。
public struct ViewerPanelView: View {
    @ObservedObject public var model: ViewerPanelModel
    public let panelWidth: Double

    public init(model: ViewerPanelModel, panelWidth: Double = 280) {
        self.model = model
        self.panelWidth = panelWidth
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(alignment: .top, spacing: 6) {
                infoCard(for: .a)
                infoCard(for: .b)
            }
            relativeSection
        }
        .padding(10)
        .frame(width: panelWidth, alignment: .leading)
        .background(Color.black.opacity(0.72))
        .cornerRadius(10)
        .foregroundColor(.white)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("SwiftUI Viewer")
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
            Spacer(minLength: 0)
            slotToggle
            Button {
                model.reset()
            } label: {
                Text("重置")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("SwiftUIViewMonitor.reset")
        }
    }

    private var slotToggle: some View {
        HStack(spacing: 2) {
            ForEach(Slot.allCases, id: \.self) { slot in
                Button {
                    model.setActiveSlot(slot)
                } label: {
                    Text(slot.rawValue)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 24, height: 20)
                        .background(model.state.activeSlot == slot ? Color.red : Color.white.opacity(0.18))
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("SwiftUIViewMonitor.slot.\(slot.rawValue)")
            }
        }
    }

    private func infoCard(for slot: Slot) -> some View {
        let snapshot = model.state.snapshot(for: slot)
        let isActive = model.state.activeSlot == slot
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(slot.rawValue)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isActive ? .red : .white.opacity(0.6))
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
                .stroke(isActive ? Color.red.opacity(0.9) : Color.white.opacity(0.2), lineWidth: isActive ? 1.5 : 1)
        )
        .accessibilityIdentifier("SwiftUIViewMonitor.list.\(slot.rawValue)")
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
