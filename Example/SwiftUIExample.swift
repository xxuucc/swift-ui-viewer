import SwiftUI
import SwiftUIViewMonitor

/// SwiftUI 生命周期接入示例（仅 DEBUG 构建启用）。
@main
struct SwiftUIViewerDemoApp: App {
    var body: some Scene {
        WindowGroup {
            DemoContentView()
                .swiftUIViewMonitor()
        }
    }
}

struct DemoContentView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("标题 Text")
                .font(.title)
                .padding(.horizontal, 20)

            HStack(spacing: 16) {
                Text("左侧元素")
                    .padding(8)
                    .background(Color.blue.opacity(0.15))
                Button("右侧按钮") {}
                    .padding(8)
                    .background(Color.red.opacity(0.15))
            }
            .padding(.horizontal, 20)

            // 使用步骤：
            // 1. 点击右上角 ViewMonitor 执行按钮进入测量模式（红蓝切换、上一次元素偏移）。
            // 2. 面板开关默认 A；点击一个元素 → 信息回显到 A 列表。
            // 3. 把开关切到 B；点击另一个元素 → 信息回显到 B 列表。
            // 4. A/B 都有值时，面板底部显示 offset-origin-x / y、offset-x / y。
            Text("切到 B 再点另一个元素，即可看到两者的相对偏移")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
