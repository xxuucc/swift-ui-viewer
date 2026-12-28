/// A / B 两个信息列表共用的行构造器，保证两侧展示格式完全一致。
public enum ElementInfoFormatter {
    /// 单个元素的完整信息行。nil 时返回空数组（由 UI 显示占位提示）。
    public static func rows(for snapshot: ElementSnapshot?) -> [InfoRow] {
        guard let snapshot else { return [] }
        var rows: [InfoRow] = [
            InfoRow(title: "class", value: snapshot.className),
            InfoRow(title: "x", value: format(snapshot.frame.origin.x)),
            InfoRow(title: "y", value: format(snapshot.frame.origin.y)),
            InfoRow(title: "width", value: format(snapshot.frame.size.width)),
            InfoRow(title: "height", value: format(snapshot.frame.size.height)),
            InfoRow(title: "background", value: hex(snapshot.backgroundColorHex)),
            InfoRow(title: "alpha", value: snapshot.alpha.map(format) ?? "None"),
            InfoRow(title: "cornerRadius", value: snapshot.cornerRadius.map(format) ?? "None"),
        ]
        // A / B 固定输出相同行集合，缺失字段显示 None，保证两列表逐行对齐。
        rows.append(InfoRow(title: "text", value: snapshot.text ?? "None"))
        rows.append(InfoRow(title: "font", value: snapshot.font?.familyName ?? "None"))
        rows.append(InfoRow(title: "fontSize", value: snapshot.font.map { format($0.pointSize) } ?? "None"))
        rows.append(InfoRow(title: "fontColor", value: hex(snapshot.font?.colorHex)))
        return rows
    }

    /// A / B 同时有元素时展示的相对信息行。
    public static func relativeRows(for offset: RelativeOffset) -> [InfoRow] {
        [
            InfoRow(title: "offset-origin-x", value: format(offset.offsetOriginX)),
            InfoRow(title: "offset-origin-y", value: format(offset.offsetOriginY)),
            InfoRow(title: "offset-x", value: format(offset.offsetX)),
            InfoRow(title: "offset-y", value: format(offset.offsetY)),
        ]
    }

    /// 与 ViewMonitor InfoRowBuilder 一致：四舍五入到小数点后 1 位，整数省略 `.0`。
    public static func format(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        guard rounded.isFinite else { return "\(value)" }
        if rounded == 0 { return "0" }
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        return String(format: "%.1f", rounded)
    }

    private static func hex(_ value: String?) -> String {
        value.map { "#\($0)" } ?? "None"
    }
}
