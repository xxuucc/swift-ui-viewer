#if canImport(UIKit)
import SwiftUI
import ViewerCore

public extension View {
    /// 在 SwiftUI 根视图上挂载 Debug UI 工具。
    func swiftUIViewMonitor(_ configuration: SwiftUIViewMonitorConfiguration = .default) -> some View {
        onAppear {
            if Thread.isMainThread {
                MainActor.assumeIsolated { SwiftUIViewMonitor.start(configuration) }
            } else {
                Task { @MainActor in SwiftUIViewMonitor.start(configuration) }
            }
        }
    }
}
#endif
