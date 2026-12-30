/// 调试 UI 自身使用与上游约定的视图 tag。
/// - `upstreamRejected` 与 ViewMonitor `MonitorConfiguration.default.rejectedTag` 保持一致，
///   上游扫描到该 tag 的视图（及其子树）会直接跳过，保证信息面板永远不会变成可选目标；
/// - `viewerInternal` 是本库降级选择源（盾 / 选择按钮）使用的 tag。
public enum ViewerOverlayTag {
    public static let upstreamRejected = 5_292_739
    public static let viewerInternal = 5_292_740
}
