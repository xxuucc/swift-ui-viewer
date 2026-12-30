#if canImport(UIKit)
import UIKit
import ViewerCore

/// 前台 scene 的 keyWindow。与 ViewMonitor 的 WindowProvider 保持相同语义，
/// 但作为桥接层自己的实现，不依赖上游内部类型。
@MainActor
enum WindowResolver {
    /// 测试注入点：单元测试宿主没有 connected scene 时可注入窗口。
    static var injectedKeyWindow: UIWindow?

    static var keyWindow: UIWindow? {
        if let injectedKeyWindow { return injectedKeyWindow }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive }
        guard let scene = active ?? scenes.first else { return nil }
        if let key = scene.keyWindow, !isDebugOverlay(key) { return key }
        return scene.windows.first { $0.windowLevel == .normal && !isDebugOverlay($0) } ?? scene.keyWindow
    }

    /// 调试 UI 覆盖窗口（面板 / 高亮 / 视图链）永不作为扫描与选层目标。
    static func isDebugOverlay(_ window: UIWindow) -> Bool {
        window.tag == ViewerOverlayTag.upstreamRejected || window.tag == ViewerOverlayTag.viewerInternal
    }
}
#endif
