/// A / B 两个元素的相对信息。
///
/// - `offsetOriginX` / `offsetOriginY`：起始点坐标 x / y 的差值（有符号，默认 B - A）。
/// - `offsetX` / `offsetY`：外框水平 / 纵向距离，正值为间距，负值为重叠宽度 / 高度（重叠部分添加负号）。
public struct RelativeOffset: Sendable, Equatable {
    public let offsetOriginX: Double
    public let offsetOriginY: Double
    public let offsetX: Double
    public let offsetY: Double

    public init(offsetOriginX: Double, offsetOriginY: Double, offsetX: Double, offsetY: Double) {
        self.offsetOriginX = offsetOriginX
        self.offsetOriginY = offsetOriginY
        self.offsetX = offsetX
        self.offsetY = offsetY
    }
}

public enum SignedOffsetCalculator {
    /// 计算 A 槽与 B 槽的带符号相对偏移。
    ///
    /// 外框距离沿用 ViewMonitor `RectRelation.between` 的公式：
    /// `max(a.minX, b.minX) - min(a.maxX, b.maxX)`。
    /// 该值在两框分离时为正（边缘间距），重叠时为负（重叠宽度，带负号），
    /// 刚好接触时为 0；内包时等于内框在该轴上的投影长度取负。
    public static func offset(
        from a: Rect,
        to b: Rect,
        direction: ComparisonDirection = .bRelativeToA
    ) -> RelativeOffset {
        let sign: Double = direction == .bRelativeToA ? 1 : -1
        return RelativeOffset(
            offsetOriginX: sign * (b.origin.x - a.origin.x),
            offsetOriginY: sign * (b.origin.y - a.origin.y),
            offsetX: max(a.minX, b.minX) - min(a.maxX, b.maxX),
            offsetY: max(a.minY, b.minY) - min(a.maxY, b.maxY)
        )
    }
}
