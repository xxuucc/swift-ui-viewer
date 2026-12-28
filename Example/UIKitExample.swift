#if canImport(UIKit)
import UIKit
import SwiftUIViewMonitor

/// UIKit 生命周期接入示例。
/// 在 App 有 window 之后调用 start()，右上角会出现 ViewMonitor 执行按钮。
final class DemoSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard #available(iOS 15.0, *) else { return }
        #if DEBUG
        SwiftUIViewMonitor.start()
        #endif
    }
}

/// 运行时可按需切换回显槽位或清空：
/// SwiftUIViewMonitor.setActiveSlot(.b)
/// SwiftUIViewMonitor.clear(.a)
/// SwiftUIViewMonitor.reset()
/// SwiftUIViewMonitor.stop()
#endif
