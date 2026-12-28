#if canImport(UIKit)
import UIKit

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
        return (active ?? scenes.first)?.keyWindow
    }
}
#endif
