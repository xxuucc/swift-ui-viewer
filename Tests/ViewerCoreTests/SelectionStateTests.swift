import Testing
@testable import ViewerCore

@Suite("A/B 槽位状态")
struct SelectionStateTests {
    private func snapshot(_ name: String, x: Double, y: Double, width: Double = 50, height: Double = 20) -> ElementSnapshot {
        ElementSnapshot(className: name, frame: Rect(x: x, y: y, width: width, height: height))
    }

    @Test("开关默认 A，点击元素回显到 A")
    func defaultSlotIsA() {
        var state = SelectionState()
        #expect(state.activeSlot == .a)
        state.select(snapshot("UILabel", x: 10, y: 20))
        #expect(state.slotA?.className == "UILabel")
        #expect(state.slotB == nil)
        #expect(state.relativeOffset == nil)
    }

    @Test("切到 B 后再点击，两个列表分别保存各自元素并给出相对信息")
    func bothSlotsProduceRelativeInfo() throws {
        var state = SelectionState()
        state.select(snapshot("UILabel", x: 10, y: 20, width: 100, height: 40))
        state.activeSlot = .b
        state.select(snapshot("UIButton", x: 130, y: 20, width: 60, height: 40))

        #expect(state.slotA?.className == "UILabel")
        #expect(state.slotB?.className == "UIButton")
        let offset = try #require(state.relativeOffset)
        #expect(offset.offsetOriginX == 120)
        #expect(offset.offsetOriginY == 0)
        #expect(offset.offsetX == 20)
        #expect(offset.offsetY == -40)
    }

    @Test("重复点击同一槽位只覆盖该槽位，不影响另一槽位")
    func overwriteOnlyActiveSlot() {
        var state = SelectionState()
        state.select(snapshot("A1", x: 0, y: 0))
        state.activeSlot = .b
        state.select(snapshot("B1", x: 100, y: 0))
        state.activeSlot = .a
        state.select(snapshot("A2", x: 5, y: 5))

        #expect(state.slotA?.className == "A2")
        #expect(state.slotB?.className == "B1")
    }

    @Test("清空单槽后相对信息消失，重置恢复默认 A")
    func clearAndReset() {
        var state = SelectionState()
        state.select(snapshot("A", x: 0, y: 0))
        state.activeSlot = .b
        state.select(snapshot("B", x: 10, y: 10))
        #expect(state.relativeOffset != nil)

        state.clear(.b)
        #expect(state.slotB == nil)
        #expect(state.relativeOffset == nil)

        state.reset()
        #expect(state.slotA == nil)
        #expect(state.slotB == nil)
        #expect(state.activeSlot == .a)
    }
}
