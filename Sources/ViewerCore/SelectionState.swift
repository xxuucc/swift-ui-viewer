/// A / B 两个回显槽位与当前开关状态。纯值类型，便于注入与单元测试。
public struct SelectionState: Sendable, Equatable {
    public var slotA: ElementSnapshot?
    public var slotB: ElementSnapshot?
    /// 点击元素时回显到哪个列表，默认 A。
    public var activeSlot: Slot = .a
    public var direction: ComparisonDirection = .bRelativeToA
    /// 最近一次选中的槽位（与当前开关可能不同，切换开关不会改变它）。
    public var latestSlot: Slot?

    public init() {}

    /// 仅当 A / B 都有元素时返回相对信息。
    public var relativeOffset: RelativeOffset? {
        guard let a = slotA, let b = slotB else { return nil }
        return SignedOffsetCalculator.offset(from: a.frame, to: b.frame, direction: direction)
    }

    /// 最新选中的元素，视图链以它为根展开。
    public var latestSnapshot: ElementSnapshot? {
        latestSlot.flatMap { snapshot(for: $0) }
    }

    public func snapshot(for slot: Slot) -> ElementSnapshot? {
        switch slot {
        case .a: return slotA
        case .b: return slotB
        }
    }

    public mutating func select(_ snapshot: ElementSnapshot) {
        switch activeSlot {
        case .a: slotA = snapshot
        case .b: slotB = snapshot
        }
        latestSlot = activeSlot
    }

    public mutating func clear(_ slot: Slot) {
        switch slot {
        case .a: slotA = nil
        case .b: slotB = nil
        }
        if latestSlot == slot {
            latestSlot = nil
        }
    }

    public mutating func reset() {
        slotA = nil
        slotB = nil
        activeSlot = .a
        latestSlot = nil
    }
}

/// 一次元素选择事件，由桥接层发出。
public struct SelectionEvent: Sendable {
    public let snapshot: ElementSnapshot

    public init(snapshot: ElementSnapshot) {
        self.snapshot = snapshot
    }
}

@MainActor
public protocol SelectionSink: AnyObject {
    func receive(_ event: SelectionEvent)
}

@MainActor
public protocol SelectionSource: AnyObject {
    func start(sink: any SelectionSink)
    func stop()
}
