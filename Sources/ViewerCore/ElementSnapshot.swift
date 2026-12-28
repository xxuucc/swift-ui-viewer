import Foundation

/// 一次点击所选中的视图元素快照。
/// 字段与 ViewMonitor 的 ViewInspection 对齐，但属于本库自己的稳定领域模型，
/// 上游结构变化不会影响 Core / UI 层。
public struct ElementSnapshot: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// 模块名去掉后的类名；SwiftUI 元素为 accessibility traits 推导的种别名（Text / Image / Button）。
    public let className: String
    /// 窗口坐标系中的 frame。
    public let frame: Rect
    public let backgroundColorHex: String?
    public let alpha: Double?
    public let cornerRadius: Double?
    public let text: String?
    public let font: FontInfo?

    public struct FontInfo: Sendable, Equatable {
        public let familyName: String
        public let pointSize: Double
        public let colorHex: String?

        public init(familyName: String, pointSize: Double, colorHex: String?) {
            self.familyName = familyName
            self.pointSize = pointSize
            self.colorHex = colorHex
        }
    }

    public init(
        id: UUID = UUID(),
        className: String,
        frame: Rect,
        backgroundColorHex: String? = nil,
        alpha: Double? = nil,
        cornerRadius: Double? = nil,
        text: String? = nil,
        font: FontInfo? = nil
    ) {
        self.id = id
        self.className = className
        self.frame = frame
        self.backgroundColorHex = backgroundColorHex
        self.alpha = alpha
        self.cornerRadius = cornerRadius
        self.text = text
        self.font = font
    }
}

/// 信息列表中的一行。A / B 两个列表共用同一套行模型与格式化规则。
public struct InfoRow: Sendable, Equatable {
    public let title: String
    public let value: String

    public init(title: String, value: String) {
        self.title = title
        self.value = value
    }
}
