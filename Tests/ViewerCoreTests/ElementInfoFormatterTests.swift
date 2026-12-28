import Testing
@testable import ViewerCore

@Suite("A/B 信息列表格式化")
struct ElementInfoFormatterTests {
    @Test("A 与 B 使用完全一致的字段与顺序")
    func identicalFormatForBothSlots() {
        let a = ElementSnapshot(
            className: "UILabel",
            frame: Rect(x: 16.666, y: 20, width: 100, height: 30),
            backgroundColorHex: "ffffff",
            alpha: 1,
            cornerRadius: 4,
            text: "Hello",
            font: .init(familyName: "SFProText", pointSize: 14, colorHex: "000000")
        )
        let b = ElementSnapshot(
            className: "UIButton",
            frame: Rect(x: 40, y: 20, width: 80, height: 30),
            backgroundColorHex: "7ed321",
            alpha: 0.8,
            cornerRadius: 0
        )
        let rowsA = ElementInfoFormatter.rows(for: a)
        let rowsB = ElementInfoFormatter.rows(for: b)
        #expect(rowsA.map(\.title) == rowsB.map(\.title))
        #expect(rowsA.map(\.title) == [
            "class", "x", "y", "width", "height",
            "background", "alpha", "cornerRadius", "text", "font", "fontSize", "fontColor"
        ])
        #expect(rowsA.first(where: { $0.title == "x" })?.value == "16.7")
        #expect(rowsA.first(where: { $0.title == "background" })?.value == "#ffffff")
        #expect(rowsB.first(where: { $0.title == "alpha" })?.value == "0.8")
        #expect(rowsB.first(where: { $0.title == "text" })?.value == "None")
        #expect(rowsB.first(where: { $0.title == "fontSize" })?.value == "None")
    }

    @Test("相对信息包含四个指定字段且格式化正确")
    func relativeRows() {
        let offset = RelativeOffset(offsetOriginX: -0.04, offsetOriginY: 0, offsetX: -40.05, offsetY: 20)
        let rows = ElementInfoFormatter.relativeRows(for: offset)
        #expect(rows.map(\.title) == ["offset-origin-x", "offset-origin-y", "offset-x", "offset-y"])
        #expect(rows.map(\.value) == ["0", "0", "-40.1", "20"])
    }

    @Test("空槽返回空列表")
    func emptyRows() {
        #expect(ElementInfoFormatter.rows(for: nil).isEmpty)
    }
}
