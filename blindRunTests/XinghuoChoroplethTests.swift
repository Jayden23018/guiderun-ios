import CoreLocation
import XCTest
@testable import blindRun

/// 星火页「本市」「全国」分档上色的纯逻辑（backend#378，设计稿 `docs/ui/mockups/xinghuo-city-nation-20261130/index.html`）。
final class XinghuoChoroplethTests: XCTestCase {
    // MARK: - 分档：档 = ceil(人数 / 最大值 × 4)

    func testZeroPeopleIsTierZeroAndTheMaximumIsTierFour() {
        XCTAssertEqual(XinghuoChoropleth.tier(0, max: 86), 0, "0 人是灰色，不是最浅一档")
        XCTAssertEqual(XinghuoChoropleth.tier(86, max: 86), 4, "最大值自己是最深一档")
        XCTAssertEqual(XinghuoChoropleth.tier(1, max: 86), 1, "有一个人就至少是 1 档；floor 会算成 0")
    }

    /// max = 86：21 / 86 × 4 = 0.977，22 / 86 × 4 = 1.023，43 / 86 × 4 = 2 整，44 / 86 × 4 = 2.047，65 / 86 × 4 = 3.023。
    func testTierBoundariesRoundUpNotToNearest() {
        XCTAssertEqual(XinghuoChoropleth.tier(21, max: 86), 1, "0.977 向上取整是 1")
        XCTAssertEqual(XinghuoChoropleth.tier(22, max: 86), 2, "1.023 向上取整是 2；四舍五入会给 1")
        XCTAssertEqual(XinghuoChoropleth.tier(43, max: 86), 2, "正好 2 不进位；多加 1 的实现会给 3")
        XCTAssertEqual(XinghuoChoropleth.tier(44, max: 86), 3, "2.047 向上取整是 3；四舍五入和 floor 都给 2")
        XCTAssertEqual(XinghuoChoropleth.tier(64, max: 86), 3, "2.977 向上取整是 3")
        XCTAssertEqual(XinghuoChoropleth.tier(65, max: 86), 4, "3.023 向上取整是 4；四舍五入会给 3")
    }

    func testTierWithNoMaximumOrFewPeople() {
        XCTAssertEqual(XinghuoChoropleth.tier(0, max: 0), 0, "范围内没有人时全灰，不能除以 0")
        XCTAssertEqual(XinghuoChoropleth.tier(5, max: 0), 0, "最大值为 0 时不分档，不崩")
        XCTAssertEqual(XinghuoChoropleth.tier(1, max: 2), 2, "人少时也有深浅：1 / 2 × 4 = 2")
        XCTAssertEqual(XinghuoChoropleth.tier(2, max: 2), 4, "人少时最大值也是最深一档")
        XCTAssertEqual(XinghuoChoropleth.tier(9, max: 4), 4, "超过最大值不会出第 5 档")
    }

    // MARK: - 省份汇总

    private func city(_ name: String, _ adcode: String, volunteers: Int, runners: Int) -> XinghuoSnapshot.Region {
        XinghuoSnapshot.Region(name: name, adcode: adcode, lat: 0, lng: 0, volunteers: volunteers, runners: runners)
    }

    func testProvinceCodeIsTheFirstTwoDigits() {
        XCTAssertEqual(XinghuoChoropleth.provinceCode("440300"), "44", "深圳属广东")
        XCTAssertEqual(XinghuoChoropleth.provinceCode("110000"), "11", "直辖市的城市编码本身就是省级")
    }

    func testProvincesAddUpCitiesOfTheSameProvince() {
        let provinces = XinghuoChoropleth.provinces([
            city("广州", "440100", volunteers: 30, runners: 8),
            city("北京", "110000", volunteers: 12, runners: 0),
            city("深圳", "440300", volunteers: 86, runners: 23),
        ])
        XCTAssertEqual(provinces.map(\.adcode), ["44", "11"], "按城市首次出现的顺序，同省只出一行")
        XCTAssertEqual(provinces[0].name, "广东", "名字取简称，不是「广东省」")
        XCTAssertEqual(provinces[0].volunteers, 116, "广州 30 + 深圳 86；只取一座城会少算")
        XCTAssertEqual(provinces[0].runners, 31, "跑者也相加，不能只加陪跑员")
        XCTAssertEqual(provinces[1].name, "北京")
        XCTAssertEqual(provinces[1].volunteers, 12, "直辖市 110000 归到 11")
    }

    func testUnknownProvinceCodeKeepsItsPeople() {
        let provinces = XinghuoChoropleth.provinces([city("某地", "990100", volunteers: 4, runners: 0)])
        XCTAssertEqual(provinces.first?.name, "99", "表里没有的编码退回编码本身")
        XCTAssertEqual(provinces.first?.volunteers, 4, "名字查不到也不能丢人数")
    }

    // MARK: - 排行

    private func area(_ code: String, _ volunteers: Int, _ runners: Int) -> XinghuoAreaTotal {
        XinghuoAreaTotal(adcode: code, name: code, volunteers: volunteers, runners: runners)
    }

    /// A、C 都是 5 位陪跑员，B 最多，D 次少，E 没有。
    private var sampleAreas: [XinghuoAreaTotal] {
        [area("A", 5, 2), area("B", 9, 0), area("C", 5, 4), area("D", 2, 7), area("E", 0, 1)]
    }

    func testRankingTiesShareARankAndTheNextRankSkips() {
        let rows = XinghuoChoropleth.ranking(sampleAreas, by: .volunteers)
        XCTAssertEqual(rows.map(\.area.adcode), ["B", "A", "C", "D"], "多的在前，并列按原顺序")
        XCTAssertEqual(rows.map(\.rank), [1, 2, 2, 4], "并列同名次，下一名跳到 4（和后端 rankInNation 同一种排法）")
    }

    func testRankingLeavesOutAreasWithNobody() {
        XCTAssertFalse(XinghuoChoropleth.ranking(sampleAreas, by: .volunteers).contains { $0.area.adcode == "E" }, "0 陪跑员的 E 不进排行")
        XCTAssertFalse(XinghuoChoropleth.ranking(sampleAreas, by: .runners).contains { $0.area.adcode == "B" }, "0 跑者的 B 不进跑者排行")
        XCTAssertEqual(XinghuoChoropleth.ranking([area("Z", 0, 0)], by: .volunteers), [], "全是 0 时排行为空")
    }

    func testRankingFollowsTheChosenMetric() {
        let rows = XinghuoChoropleth.ranking(sampleAreas, by: .runners)
        XCTAssertEqual(rows.map(\.area.adcode), ["D", "C", "A", "E"], "跑者模式按跑者排：和陪跑员模式的顺序不同")
        XCTAssertEqual(rows.map(\.rank), [1, 2, 3, 4], "跑者数各不相同，名次连续")
    }

    // MARK: - 卡片列哪几行

    private var sixAreas: [XinghuoRankRow] {
        XinghuoChoropleth.ranking([area("a", 10, 0), area("b", 9, 0), area("c", 8, 0), area("d", 7, 0), area("e", 6, 0), area("f", 5, 0)],
                                  by: .volunteers)
    }

    func testRowsKeepTheTopWhenThePinnedAreaIsAlreadyInIt() {
        let rows = XinghuoChoropleth.rows(sixAreas, limit: 4, pinned: ["b"])
        XCTAssertEqual(rows.map(\.area.adcode), ["a", "b", "c", "d"], "在前四名里就不动")
    }

    func testRowsReplaceTheLastRowWithAPinnedAreaOutsideTheTop() {
        let rows = XinghuoChoropleth.rows(sixAreas, limit: 4, pinned: ["f"])
        XCTAssertEqual(rows.map(\.area.adcode), ["a", "b", "c", "f"], "不在前四名时固定替换最后一行")
        XCTAssertEqual(rows.last?.rank, 6, "替上来的行保留它真实的名次")
    }

    func testRowsDoNotAddAPinnedAreaWithNobody() {
        let rows = XinghuoChoropleth.rows(sixAreas, limit: 4, pinned: ["zero"])
        XCTAssertEqual(rows.map(\.area.adcode), ["a", "b", "c", "d"], "所在区 0 人不在排行里，不加")
        XCTAssertEqual(XinghuoChoropleth.rows(sixAreas, limit: 4, pinned: []).count, 4, "没有 pinned 就只列前几名")
    }

    /// 点中了前几名里的一个区，你所在的区（在前几名之外）也要留着：两个都钉住。
    func testRowsKeepBothYourAreaAndTheSelectedOne() {
        let selectedInTop = XinghuoChoropleth.rows(sixAreas, limit: 4, pinned: ["f", "a"])
        XCTAssertEqual(selectedInTop.map(\.area.adcode), ["a", "b", "c", "f"], "点中的在前几名里时，你那一行仍替换最后一行")
        let bothOutside = XinghuoChoropleth.rows(sixAreas, limit: 4, pinned: ["f", "e"])
        XCTAssertEqual(bothOutside.map(\.area.adcode), ["a", "b", "e", "f"], "两个都在前几名之外：顶掉最后两行，按名次排")
    }

    func testRowsKeepAShortRankingAsIs() {
        let short = Array(sixAreas.prefix(2))
        XCTAssertEqual(XinghuoChoropleth.rows(short, limit: 4, pinned: ["a"]).map(\.area.adcode), ["a", "b"], "排行不足 limit 时原样，不补行")
        XCTAssertEqual(XinghuoChoropleth.rows([], limit: 4, pinned: ["a"]), [], "空排行没有可替换的行，不崩")
    }

    // MARK: - 点在区内

    /// 逆时针的正方形环 [x0, x0+size] × [y0, y0+size]（lng = x，lat = y）。
    private func square(_ x0: Double, _ y0: Double, _ size: Double) -> [Double] {
        [x0, y0, x0 + size, y0, x0 + size, y0 + size, x0, y0 + size]
    }

    private func boundary(_ rings: [[Double]], code: String = "1", centerLat: Double = 0.5, centerLng: Double = 0.5) -> XinghuoBoundary {
        XinghuoBoundary(adcode: code, name: code, centerLat: centerLat, centerLng: centerLng, rings: rings)
    }

    private func point(_ lng: Double, _ lat: Double) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }

    func testContainsSeparatesInsideFromOutside() {
        let b = boundary([square(0, 0, 10)])
        XCTAssertTrue(b.contains(point(5, 5)), "正方形中心在内")
        XCTAssertFalse(b.contains(point(11, 5)), "东边在外")
        XCTAssertFalse(b.contains(point(5, -1)), "南边在外")
    }

    func testContainsTreatsAHoleAsOutside() {
        let b = boundary([square(0, 0, 10), square(4, 4, 2)])
        XCTAssertFalse(b.contains(point(5, 5)), "洞里奇偶规则算外（区里的飞地属别的区）")
        XCTAssertTrue(b.contains(point(2, 2)), "洞外、大环内算内")
    }

    func testContainsCountsEveryDisjointRing() {
        let b = boundary([square(0, 0, 4), square(20, 0, 4)])
        XCTAssertTrue(b.contains(point(2, 2)), "主体在内")
        XCTAssertTrue(b.contains(point(22, 2)), "飞地也算这个区")
        XCTAssertFalse(b.contains(point(12, 2)), "两个环之间在外")
    }

    func testDistrictContainingNeedsACoordinate() {
        let a = boundary([square(0, 0, 10)], code: "A")
        let b = boundary([square(20, 0, 10)], code: "B")
        XCTAssertNil(XinghuoChoropleth.district(containing: nil, in: [a, b]), "没有坐标就不知道你在哪个区")
        XCTAssertEqual(XinghuoChoropleth.district(containing: point(25, 5), in: [a, b])?.adcode, "B", "落在第二个区里就返回它")
        XCTAssertNil(XinghuoChoropleth.district(containing: point(15, 5), in: [a, b]), "两个区之间不属于任何区")
    }

    // MARK: - 高德边界字符串

    func testParsesOneRingAndSkipsBadPoints() {
        let rings = XinghuoBoundary.rings(fromAMap: ["0,0;1,0;oops;1,1;1,2,3;0,1"], tolerance: 0.001)
        XCTAssertEqual(rings, [[0, 0, 1, 0, 1, 1, 0, 1]], "坏点（非数字、多于两段）跳过，其余按序保留")
    }

    func testSplitsSeveralRingsInOneStringAndAcrossStrings() {
        let rings = XinghuoBoundary.rings(fromAMap: ["0,0;1,0;1,1;0,1|5,5;6,5;6,6;5,6", "9,9;10,9;10,10;9,10"], tolerance: 0.001)
        XCTAssertEqual(rings.count, 3, "一个字符串里用 | 分隔的环和多个字符串都要收")
        XCTAssertEqual(rings[1], [5, 5, 6, 5, 6, 6, 5, 6], "第二个环原样")
    }

    func testSimplifyDropsCollinearMiddlePointsButKeepsTheEnds() {
        let simplified = XinghuoBoundary.simplify([0, 0, 1, 0, 2, 0, 3, 0, 3, 3], tolerance: 0.01)
        XCTAssertEqual(simplified, [0, 0, 3, 0, 3, 3], "(1,0)(2,0) 在线上被去掉，首尾和拐点留下")
        XCTAssertEqual(XinghuoBoundary.simplify([0, 0, 1, 0, 2, 0], tolerance: 0), [0, 0, 1, 0, 2, 0], "容差 0 不抽稀")
    }

    func testDropsRingsSmallerThanThreeTimesTheTolerance() {
        let tiny = "0,0;0.02,0;0.02,0.02;0,0.02"
        let big = "0,0;0.04,0;0.04,0.04;0,0.04"
        XCTAssertEqual(XinghuoBoundary.rings(fromAMap: [tiny], tolerance: 0.01), [], "0.02 比 3 倍容差 0.03 小，是看不见的小岛")
        XCTAssertEqual(XinghuoBoundary.rings(fromAMap: [big], tolerance: 0.01).count, 1, "0.04 大于 0.03，留下")
        XCTAssertEqual(XinghuoBoundary.rings(fromAMap: ["0,0;1,1;2,2"], tolerance: 0.01), [], "抽稀后不足 4 个点不成环")
    }

    // MARK: - 区名写在哪

    func testLabelSitsAtTheCentroidOfAConvexRing() {
        let label = boundary([square(0, 0, 2)], centerLat: 9, centerLng: 9).labelCoordinate
        XCTAssertEqual(label.longitude, 1, accuracy: 1e-9, "正方形重心的经度")
        XCTAssertEqual(label.latitude, 1, accuracy: 1e-9, "正方形重心的纬度；用了中心点会是 9")
    }

    func testLabelFallsBackToTheCenterWhenTheCentroidIsOutside() {
        // U 形：外框 3×3，中间 (1…2)×(1…3) 是缺口；重心 (1.5, 1.36) 落在缺口里。
        let u: [Double] = [0, 0, 3, 0, 3, 3, 2, 3, 2, 1, 1, 1, 1, 3, 0, 3]
        let b = boundary([u], centerLat: 0.5, centerLng: 0.5)
        XCTAssertFalse(b.contains(point(1.5, 1.36)), "前提：U 形的重心在区外")
        XCTAssertEqual(b.labelCoordinate.latitude, 0.5, accuracy: 1e-9, "重心在外时用高德的中心点")
        XCTAssertEqual(b.labelCoordinate.longitude, 0.5, accuracy: 1e-9, "经度也是中心点的")
    }

    /// 全国一档的颜色（负责人 2026-12-01：暖米色底，不要纯灰）：0 档就是底色；有人的省是分档色占 55%、底色占 45% 混出来的。
    /// 最深一档 0xDD7417 混在 0xEFEDE6 上是 0xE5AA74（手算：229、170、116）。直接用分档色或直接用灰色的实现过不了。
    func testNationTierColorsAreTheTierToneMixedOnTheWarmLand() {
        let tones = AppColors.Xinghuo.volunteerTierTones
        XCTAssertEqual(AppColors.Xinghuo.nationTierRGB(0, metric: tones, isDark: false), 0xEFEDE6)
        XCTAssertEqual(AppColors.Xinghuo.nationTierRGB(4, metric: tones, isDark: false), 0xE5AA74)
        XCTAssertNotEqual(AppColors.Xinghuo.nationTierRGB(0, metric: tones, isDark: false), AppColors.Xinghuo.emptyTierTone.light)
    }
}
