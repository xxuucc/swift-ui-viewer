import Testing
@testable import ViewerCore

@Suite("带符号相对偏移计算")
struct SignedOffsetCalculatorTests {
    @Test("外框分离时 offset-x / offset-y 为正的边缘间距")
    func separated() {
        let a = Rect(x: 20, y: 100, width: 100, height: 40)
        let b = Rect(x: 150, y: 180, width: 80, height: 40)
        let offset = SignedOffsetCalculator.offset(from: a, to: b)
        #expect(offset.offsetOriginX == 130)
        #expect(offset.offsetOriginY == 80)
        #expect(offset.offsetX == 30)   // 150 - 120
        #expect(offset.offsetY == 40)   // 180 - 140
    }

    @Test("水平重叠、纵向分离时仅重叠轴带负号")
    func overlapOnOneAxis() {
        let a = Rect(x: 0, y: 0, width: 100, height: 40)
        let b = Rect(x: 60, y: 80, width: 100, height: 40)
        let offset = SignedOffsetCalculator.offset(from: a, to: b)
        #expect(offset.offsetOriginX == 60)
        #expect(offset.offsetOriginY == 80)
        #expect(offset.offsetX == -40)  // 重叠 40，添加负号
        #expect(offset.offsetY == 40)   // 间距 40
    }

    @Test("完全重叠时两轴均为负的重叠尺寸")
    func identicalFrames() {
        let a = Rect(x: 10, y: 20, width: 50, height: 30)
        let offset = SignedOffsetCalculator.offset(from: a, to: a)
        #expect(offset.offsetOriginX == 0)
        #expect(offset.offsetOriginY == 0)
        #expect(offset.offsetX == -50)
        #expect(offset.offsetY == -30)
    }

    @Test("边缘刚好接触时为 0")
    func touching() {
        let a = Rect(x: 0, y: 0, width: 100, height: 40)
        let b = Rect(x: 100, y: 40, width: 50, height: 20)
        let offset = SignedOffsetCalculator.offset(from: a, to: b)
        #expect(offset.offsetX == 0)
        #expect(offset.offsetY == 0)
    }

    @Test("内包时外框距离为内侧框投影尺寸取负")
    func contained() {
        let outer = Rect(x: 0, y: 0, width: 200, height: 100)
        let inner = Rect(x: 50, y: 20, width: 60, height: 30)
        let offset = SignedOffsetCalculator.offset(from: outer, to: inner)
        #expect(offset.offsetOriginX == 50)
        #expect(offset.offsetOriginY == 20)
        #expect(offset.offsetX == -60)
        #expect(offset.offsetY == -30)
    }

    @Test("起点差值方向可在 B 相对 A 与 A 相对 B 间切换")
    func direction() {
        let a = Rect(x: 10, y: 20, width: 30, height: 30)
        let b = Rect(x: 50, y: 70, width: 30, height: 30)
        let bToA = SignedOffsetCalculator.offset(from: a, to: b, direction: .bRelativeToA)
        let aToB = SignedOffsetCalculator.offset(from: a, to: b, direction: .aRelativeToB)
        #expect(bToA.offsetOriginX == 40)
        #expect(bToA.offsetOriginY == 50)
        #expect(aToB.offsetOriginX == -40)
        #expect(aToB.offsetOriginY == -50)
        // 外框距离是对称量，与方向无关
        #expect(bToA.offsetX == aToB.offsetX)
        #expect(bToA.offsetY == aToB.offsetY)
    }
}
