#if canImport(UIKit)
import Combine
import ViewerCore

/// 面板展示状态。同时充当 SelectionSource 的 SelectionSink。
@MainActor
public final class ViewerPanelModel: ObservableObject, SelectionSink {
    @Published public private(set) var state: SelectionState

    public init(configuration: SwiftUIViewMonitorConfiguration = .default) {
        var initial = SelectionState()
        initial.direction = configuration.direction
        self.state = initial
    }

    public func receive(_ event: SelectionEvent) {
        state.select(event.snapshot)
    }

    public func setActiveSlot(_ slot: Slot) {
        state.activeSlot = slot
    }

    public func clear(_ slot: Slot) {
        state.clear(slot)
    }

    public func reset() {
        state.reset()
    }
}
#endif
