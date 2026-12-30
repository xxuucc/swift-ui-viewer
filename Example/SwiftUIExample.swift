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
            // 1. 点击右上角 ViewMonitor 执行按钮开启后，A/B 信息框才出现。
            // 2. 面板开关默认 A；点击一个元素 → 红色框 + 信息回显到 A 列表。
            // 3. 把开关切到 B；点击另一个元素 → 蓝色框 + 信息回显到 B 列表。
            // 4. A/B 都有值时，面板显示相对信息；最后一行「显示视图链」可点选父节点/直接子元素，
            //    点选后先框选并询问，确认后才成为新的当前节点。
            // 5. 直接拖动面板顶部标题行，可把面板挪开去点选下方元素。
            // 6. 重置清空 A/B 并恢复默认 A，回到未选中任何元素的状态。
            Text("切到 B 再点另一个元素，即可看到两者的相对偏移")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
