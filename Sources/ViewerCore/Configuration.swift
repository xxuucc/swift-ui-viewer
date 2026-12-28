/// 对外配置。纯值类型，不含 UIKit 依赖。
public struct SwiftUIViewMonitorConfiguration: Sendable {
    /// 隐藏 ViewMonitor 自带的单列表 InfoView，避免与 A/B 两个列表重复。
    public var hidesUpstreamInfoPanel: Bool = true
    /// A/B 面板宽度（pt）。
    public var panelWidth: Double = 280
    /// 选择源策略，默认优先复用 ViewMonitor 并在 hook 不可用时降级。
    public var source: SelectionSourcePreference = .viewMonitorWithFallback
    /// 相对信息中起点坐标差值的方向，默认 B 相对 A。
    public var direction: ComparisonDirection = .bRelativeToA
    /// DEBUG 构建下是否自动调用 ViewMonitor.enableSwiftUIElementDetection()。
    public var enablesSwiftUIElementDetection: Bool = true

    public static let `default` = SwiftUIViewMonitorConfiguration()

    public init() {}
}
