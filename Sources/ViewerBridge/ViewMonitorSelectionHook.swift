#if canImport(UIKit)
import Foundation
import UIKit

/// 上游 ViewMonitor 的运行时桥接点。
///
/// 这是整个项目中 **唯一** 依赖 ViewMonitor 内部实现的地方：
/// - `MonitorOverlay.selectWithSender:`：元素被点击时触发，hook 后读取被点按钮的 frame；
/// - `MonitorLauncherButton.toggle`：右上角执行按钮切换测量模式，hook 后通知面板显隐。
///
/// 若上游版本改名或移除这些 selector，install() 返回 false，桥接层自动降级到内置选择源，
/// 上层 Core / UI / Facade 无需任何改动。
@MainActor
enum ViewMonitorSelectionHook {
    /// 元素被点击的回调：参数为被点击的按钮与上游切换后的选中态。
    static var handler: ((UIView, Bool) -> Void)?

    /// 测量模式开/关回调（由右上角执行按钮切换）。
    static var activityHandler: ((Bool) -> Void)?

    private static let overlayClassName = "ViewMonitor.MonitorOverlay"
    private static let originalSelector = Selector(("selectWithSender:"))
    private static let hookSelector = #selector(HookProxy.hookSelectWithSender(_:))
    private static var installed = false

    private static let launcherClassName = "ViewMonitor.MonitorLauncherButton"
    private static let launcherOriginalSelector = Selector(("toggle"))
    private static let launcherHookSelector = #selector(LauncherHookProxy.hookToggle)
    private static var launcherInstalled = false

    /// 挂接元素选择入口，成功返回 true；重复调用是幂等的。
    @discardableResult
    static func install() -> Bool {
        if installed { return true }
        guard let overlayClass = NSClassFromString(overlayClassName),
              let originalMethod = class_getInstanceMethod(overlayClass, originalSelector),
              let proxyMethod = class_getInstanceMethod(HookProxy.self, #selector(HookProxy.hookSelectWithSender(_:))),
              let originalEncoding = method_getTypeEncoding(originalMethod),
              let proxyEncoding = method_getTypeEncoding(proxyMethod),
              String(cString: originalEncoding) == String(cString: proxyEncoding)
        else {
            return false
        }

        guard class_addMethod(
            overlayClass,
            hookSelector,
            method_getImplementation(proxyMethod),
            proxyEncoding
        ), let hookedMethod = class_getInstanceMethod(overlayClass, hookSelector) else {
            return false
        }
        method_exchangeImplementations(originalMethod, hookedMethod)
        installed = true
        return true
    }

    /// 挂接执行按钮的测量模式切换入口，成功返回 true；重复调用是幂等的。
    @discardableResult
    static func installLauncherHook() -> Bool {
        if launcherInstalled { return true }
        guard let launcherClass = NSClassFromString(launcherClassName),
              let originalMethod = class_getInstanceMethod(launcherClass, launcherOriginalSelector),
              let proxyMethod = class_getInstanceMethod(LauncherHookProxy.self, #selector(LauncherHookProxy.hookToggle)),
              let originalEncoding = method_getTypeEncoding(originalMethod),
              let proxyEncoding = method_getTypeEncoding(proxyMethod),
              String(cString: originalEncoding) == String(cString: proxyEncoding)
        else {
            return false
        }
        guard class_addMethod(
            launcherClass,
            launcherHookSelector,
            method_getImplementation(proxyMethod),
            proxyEncoding
        ), let hookedMethod = class_getInstanceMethod(launcherClass, launcherHookSelector) else {
            return false
        }
        method_exchangeImplementations(originalMethod, hookedMethod)
        launcherInstalled = true
        return true
    }

    /// 仅供契约测试使用：确认当前运行时的 hook 入口是否可用。
    static func isAvailable() -> Bool {
        guard let overlayClass = NSClassFromString(overlayClassName),
              let method = class_getInstanceMethod(overlayClass, originalSelector),
              let proxyMethod = class_getInstanceMethod(HookProxy.self, #selector(HookProxy.hookSelectWithSender(_:))),
              let originalEncoding = method_getTypeEncoding(method),
              let proxyEncoding = method_getTypeEncoding(proxyMethod) else { return false }
        return String(cString: originalEncoding) == String(cString: proxyEncoding)
    }

    static func isLauncherHookAvailable() -> Bool {
        guard let launcherClass = NSClassFromString(launcherClassName),
              let method = class_getInstanceMethod(launcherClass, launcherOriginalSelector),
              let proxyMethod = class_getInstanceMethod(LauncherHookProxy.self, #selector(LauncherHookProxy.hookToggle)),
              let originalEncoding = method_getTypeEncoding(method),
              let proxyEncoding = method_getTypeEncoding(proxyMethod) else { return false }
        return String(cString: originalEncoding) == String(cString: proxyEncoding)
    }
}

/// IMP 宿主体。swizzle 后 self 在运行时其实是 MonitorOverlay 实例，
/// 因此这里不能访问自身存储属性，只能通过静态入口回调桥接层。
private final class HookProxy: NSObject {
    @objc(swiftUIViewMonitor_hookSelectWithSender:)
    func hookSelectWithSender(_ sender: AnyObject) {
        // 交换后 hookSelector 指向 ViewMonitor 的原始 select(sender:)，
        // 用动态派发调用原实现。注意：这里不能写成静态调用，否则会被判定为无限递归。
        self.perform(#selector(HookProxy.hookSelectWithSender(_:)), with: sender)

        guard Thread.isMainThread, let button = sender as? UIButton else { return }
        MainActor.assumeIsolated {
            ViewMonitorSelectionHook.handler?(button, button.isSelected)
        }
    }
}

/// 执行按钮的 IMP 宿主体；运行时 self 为 MonitorLauncherButton 实例。
private final class LauncherHookProxy: NSObject {
    @objc(swiftUIViewMonitor_hookToggle)
    func hookToggle() {
        self.perform(#selector(LauncherHookProxy.hookToggle))
        guard Thread.isMainThread else { return }
        // self 在运行时是 MonitorLauncherButton（UIControl 子类）；经 AnyObject 做动态转换，
        // 避免编译器按静态类型把不相关类的转换折叠成 nil。
        let object: AnyObject = self
        guard let control = object as? UIControl else { return }
        MainActor.assumeIsolated {
            ViewMonitorSelectionHook.activityHandler?(control.isSelected)
        }
    }
}
#endif
