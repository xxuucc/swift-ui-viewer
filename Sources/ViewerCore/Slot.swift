/// 回显槽位。默认 A。
public enum Slot: String, Sendable, CaseIterable {
    case a = "A"
    case b = "B"
}

/// 选择源策略。桥接层据此决定使用 ViewMonitor hook 还是内置降级选择源。
public enum SelectionSourcePreference: Sendable {
    /// 默认：优先挂接 ViewMonitor，挂接失败自动降级到内置选择源。
    case viewMonitorWithFallback
    /// 仅使用 ViewMonitor，挂接失败时不启动选择能力。
    case viewMonitorOnly
    /// 跳过 ViewMonitor，直接使用内置选择源。
    case builtIn
}

/// 相对信息中起点坐标差值的方向。
/// - `bRelativeToA`：默认，B 相对 A（B.origin - A.origin）。
/// - `aRelativeToB`：A 相对 B（A.origin - B.origin）。
/// 外框距离 `offset-x` / `offset-y` 与方向无关（对称量）。
public enum ComparisonDirection: Sendable {
    case bRelativeToA
    case aRelativeToB
}
