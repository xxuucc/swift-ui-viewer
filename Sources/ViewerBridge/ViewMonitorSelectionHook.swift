#if canImport(UIKit)
import Foundation
import UIKit

/// 上游 ViewMonitor 选择事件的运行时桥接点。
///
/// 这是整个项目中 **唯一** 依赖 ViewMonitor 内部实现的地方：
/// ViewMonitor 2.4.0 的 `MonitorOverlay` 暴露了 `@objc func select(sender: MonitorButton)`
/// （ObjC selector 为 `selectWithSender:`），通过 method swizzling 在它完成红蓝边框绘制后
/// 读取被点击按钮的 frame，交给桥接层转换成稳定的 SelectionEvent。
///
/// 若上游版本改名或移除该 selector，install() 返回 false，桥接层自动降级到内置选择源，
/// 上层 Core / UI / Facade 无需任何改动。
@MainActor
enum ViewMonitorSelectionHook {
    /// 由 ViewMonitorBridge 注入的回调，参数为被点击的按钮与选中态。
    static var handler: ((UIView, Bool) -> Void)?

    private static let overlayClassName = "ViewMonitor.MonitorOverlay"
    private static let originalSelector = Selector(("selectWithSender:"))
    private static let hookSelector = #selector(HookProxy.hookSelectWithSender(_:))
    private static var installed = false

    /// 挂接成功返回 true；重复调用是幂等的。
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

    /// 仅供契约测试使用：确认当前运行时的 hook 入口是否可用。
    static func isAvailable() -> Bool {
        guard let overlayClass = NSClassFromString(overlayClassName),
              let method = class_getInstanceMethod(overlayClass, originalSelector),
              let proxyMethod = class_getInstanceMethod(HookProxy.self, #selector(HookProxy.hookSelectWithSender(_:))),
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
        // 用动态派发调用原实现，先让上游完成红蓝描边与上一次元素偏移计算。
        // 注意：这里不能写成静态调用，否则既会递归也会被编译器判定为无限递归。
        self.perform(#selector(HookProxy.hookSelectWithSender(_:)), with: sender)

        guard Thread.isMainThread, let button = sender as? UIButton else { return }
        MainActor.assumeIsolated {
            ViewMonitorSelectionHook.handler?(button, button.isSelected)
        }
    }
}
#endif
