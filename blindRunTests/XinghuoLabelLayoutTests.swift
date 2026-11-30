import CoreGraphics
import XCTest
@testable import blindRun

/// 本市区名和人数放在哪里（2026-11-30 调度会话验收：地图缩小后福田 16、宝安 12、龙华 10 没名字，光明 3、坪山 3、盐田 2 反而写着）。
/// 规则：你所在的区始终写；其余按人数从多到少占位，挤不下的才省掉人少的；两行放不下时只写人数。
final class XinghuoLabelLayoutTests: XCTestCase {
    private let nameSize = CGSize(width: 40, height: 16)
    private let count = CGSize(width: 22, height: 20)
    /// 「你」的点：20×20，在 (200, 300)。
    private let me = CGRect(x: 190, y: 290, width: 20, height: 20)

    private func item(_ code: String, _ people: Int, at point: CGPoint, forced: Bool = false) -> XinghuoLabelLayout.Item {
        XinghuoLabelLayout.Item(code: code, count: people, anchor: point, isForced: forced, nameSize: nameSize, countSize: count)
    }

    /// 你所在的区（南山）的字压在「你」上要挪开，但不能挪到人多的邻区（福田，就在点的正上方）头上，把它挤掉。
    func testYourDistrictDoesNotPushOutABusierNeighbour() {
        let placed = XinghuoLabelLayout.place([
            item("nanshan", 22, at: CGPoint(x: 200, y: 300), forced: true),
            item("futian", 16, at: CGPoint(x: 200, y: 255)),
            item("guangming", 3, at: CGPoint(x: 80, y: 120)),
        ], avoiding: me)
        let codes = Set(placed.map(\.code))
        XCTAssertTrue(codes.contains("nanshan"), "你所在的区始终写")
        XCTAssertTrue(codes.contains("futian"), "人数第二的福田被你所在区的字挤掉了")
        XCTAssertTrue(codes.contains("guangming"))
        for label in placed {
            XCTAssertFalse(label.frame.intersects(me), "\(label.code) 的字压在「你」上")
        }
        for (index, lhs) in placed.enumerated() {
            for rhs in placed[(index + 1)...] {
                XCTAssertFalse(lhs.frame.intersects(rhs.frame), "\(lhs.code) 和 \(rhs.code) 叠在一起")
            }
        }
    }

    /// 全国「你在深圳」很宽：广东的字挪开时留在广东的框里，不挪到右边的海上。
    func testYourProvinceLabelStaysInsideItsProvince() throws {
        let wide = CGRect(x: 190, y: 290, width: 90, height: 30)
        var guangdong = item("44", 0, at: CGPoint(x: 200, y: 300), forced: true)
        guangdong = XinghuoLabelLayout.Item(code: "44", count: 0, anchor: guangdong.anchor, isForced: true, nameSize: nameSize, countSize: .zero,
                                            bounds: CGRect(x: 150, y: 260, width: 70, height: 60))
        let placed = try XCTUnwrap(XinghuoLabelLayout.place([guangdong], avoiding: wide).first)
        XCTAssertTrue(guangdong.bounds.contains(CGPoint(x: placed.frame.midX, y: placed.frame.midY)), "广东的字落在框外：\(placed.frame)")
    }

        /// 两个区挤在一起只能写一个：写人多的。
    func testTheBusierDistrictWinsWhenTwoCollide() {
        let placed = XinghuoLabelLayout.place([
            item("few", 3, at: CGPoint(x: 100, y: 100)),
            item("many", 10, at: CGPoint(x: 104, y: 104)),
        ], avoiding: nil)
        XCTAssertTrue(placed.contains { $0.code == "many" })
        XCTAssertFalse(placed.contains { $0.code == "many" && $0.namePoint == nil && $0.countPoint == nil })
    }

    /// 名字加人数两行放不下、只写人数放得下：只写人数，不整个省掉。
    func testFallsBackToTheCountAloneWhenTwoLinesDoNotFit() throws {
        // 上下各有一个人更多的区把两行的高度占掉，中间只剩一行人数的空。
        let placed = XinghuoLabelLayout.place([
            item("top", 30, at: CGPoint(x: 100, y: 70)),
            item("bottom", 30, at: CGPoint(x: 100, y: 130)),
            item("middle", 12, at: CGPoint(x: 100, y: 100)),
        ], avoiding: nil)
        let middle = try XCTUnwrap(placed.first { $0.code == "middle" }, "中间那个区整个没写")
        XCTAssertNil(middle.namePoint)
        XCTAssertNotNil(middle.countPoint)
    }

    /// 你所在的区放在正中后，邻区的重心可能落在可见区域外（标题、范围切换底下）：那里不写字。挪半行能回到可见区域里的照写。
    func testLabelsStayInsideTheVisibleArea() {
        let visible = CGRect(x: 16, y: 200, width: 361, height: 300)
        let placed = XinghuoLabelLayout.place([
            item("guangming", 3, at: CGPoint(x: 150, y: 180)),
            item("baoan", 12, at: CGPoint(x: 120, y: 212)),
            item("futian", 16, at: CGPoint(x: 250, y: 350)),
        ], avoiding: nil, within: visible)
        XCTAssertFalse(placed.contains { $0.code == "guangming" }, "光明的字写到了可见区域上面")
        XCTAssertEqual(Set(placed.map(\.code)), ["baoan", "futian"])
        for label in placed {
            XCTAssertTrue(visible.contains(label.frame), "\(label.code) 的字出了可见区域：\(label.frame)")
        }
    }
}
