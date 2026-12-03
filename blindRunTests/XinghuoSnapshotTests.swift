import CoreLocation
import XCTest
@testable import blindRun

/// 星火页 v2（backend#378 契约 2026-11-29、设计稿 `docs/ui/mockups/xinghuo-presence-20261129/design.html`）。
@MainActor
final class XinghuoSnapshotTests: XCTestCase {
    private let shenzhenBay = CLLocationCoordinate2D(latitude: 22.5159, longitude: 113.9446)

    // MARK: - 解码

    /// 契约示例形状。`adcode` 一处给字符串一处给数字：两种都要收。
    private static let fullJSON = """
    {
      "generatedAt": "2026-11-29T09:41:00+08:00",
      "nearby": { "radiusKm": 3, "volunteers": 12, "runners": 4,
                  "areas": [ { "lat": 22.52, "lng": 113.93, "kind": "VOLUNTEER", "level": 3 },
                             { "lat": 22.51, "lng": 113.95, "kind": "RUNNER", "level": 1 },
                             { "lat": 22.50, "lng": 113.96, "kind": "COACH", "level": 2 } ] },
      "activity": { "pairsRunning": 3, "completedToday": 9, "kmToday": 43.5 },
      "city": { "name": "深圳", "adcode": "440300", "volunteers": 86, "runners": 23, "rankInNation": 4,
                "districts": [ { "name": "南山区", "adcode": 440305, "lat": 22.53, "lng": 113.93, "volunteers": 22, "runners": 6 } ] },
      "nation": { "volunteers": 1204, "runners": 318, "citiesLit": 24,
                  "cities": [ { "name": "深圳", "adcode": "440300", "lat": 22.5, "lng": 114.1, "volunteers": 86, "runners": 23 } ] }
    }
    """

    func testDecodesTheContractShapeAndKeepsUnknownKindsWithoutFailing() throws {
        let snapshot = try JSONDecoder().decode(XinghuoSnapshot.self, from: Data(Self.fullJSON.utf8))
        let nearby = try XCTUnwrap(snapshot.nearby)
        XCTAssertEqual(nearby.radiusKm, 3)
        XCTAssertEqual(nearby.areas.map(\.kind), [.volunteer, .runner, .unknown("COACH")],
                       "后端加了新的 kind：这一片不画，整份响应不能因此解码失败")
        XCTAssertEqual(snapshot.activity.kmToday, 43.5)
        XCTAssertEqual(snapshot.city?.districts.first?.adcode, "440305", "数字形式的 adcode 也要收")
        XCTAssertEqual(snapshot.city?.rankInNation, 4)
        XCTAssertEqual(snapshot.nation.cities.count, 1)
    }

    /// 不带坐标时 `nearby` 与 `city` 都是 `null`（契约）。
    func testDecodesNullNearbyAndCity() throws {
        let json = """
        { "generatedAt": null, "nearby": null, "activity": { "pairsRunning": 0, "completedToday": 0, "kmToday": 0 },
          "city": null, "nation": { "volunteers": 146, "runners": 39, "citiesLit": 9, "cities": [] } }
        """
        let snapshot = try JSONDecoder().decode(XinghuoSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(snapshot.nearby)
        XCTAssertNil(snapshot.city)
        XCTAssertEqual(snapshot.nation.volunteers, 146)
    }

    // MARK: - 附近的摘要句（两端各一组）

    func testVolunteerNearbySummaryMatchesTheDesign() throws {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let text = XinghuoCopy.nearbySummary(snapshot, nearby: try XCTUnwrap(snapshot.nearby), role: .volunteer, origin: shenzhenBay)
        XCTAssertEqual(
            text,
            "3 公里内有 12 位陪跑员，还有 4 位跑者。最密的一片在你西北方向。此刻 3 对正在同行，今天已有 9 对跑完，共 43 公里。本市一共 86 位陪跑员、23 位跑者。"
        )
    }

    /// 跑者端也提别的跑者（负责人 2026-11-29），但换成跑者的说法。
    func testRunnerNearbySummaryUsesTheRunnerWording() throws {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let text = XinghuoCopy.nearbySummary(snapshot, nearby: try XCTUnwrap(snapshot.nearby), role: .blind, origin: shenzhenBay)
        XCTAssertEqual(
            text,
            "3 公里内有 12 位陪跑员愿意陪你跑，还有 4 位和你一样的跑者。陪跑员最密的一片在你西北方向。此刻 3 对正在同行，今天已有 9 对跑完，共 43 公里。本市一共 86 位陪跑员、23 位跑者。"
        )
    }

    /// 人少：后端已放大到 10 公里。如实说「附近人还不多」，不说方向。
    func testSparseNearbySaysItWidenedTheRadius() throws {
        let snapshot = XinghuoSnapshot.sample(.sparse, around: shenzhenBay)
        let nearby = try XCTUnwrap(snapshot.nearby)
        XCTAssertEqual(
            XinghuoCopy.nearbySummary(snapshot, nearby: nearby, role: .volunteer, origin: shenzhenBay),
            "10 公里内有 2 位陪跑员，还有 1 位跑者。附近人还不多。此刻 1 对正在同行，今天已有 4 对跑完，共 17 公里。本市一共 9 位陪跑员、3 位跑者。"
        )
        let card = XinghuoCopy.nearbyCard(snapshot, nearby: nearby, role: .blind, origin: shenzhenBay)
        XCTAssertEqual(card.detail, "3 公里内人还不多，已经帮你看到 10 公里")
        XCTAssertEqual(card.headline, "位陪跑员愿意陪你跑")
    }

    /// 全是 0：不念、不显示「0 位」。
    func testZeroCountsSayNotYetInsteadOfZero() {
        let snapshot = Self.emptySnapshot(withCity: true)
        let nearby = snapshot.nearby!
        for role in [UserRole.volunteer, .blind] {
            let text = XinghuoCopy.nearbySummary(snapshot, nearby: nearby, role: role, origin: shenzhenBay)
            XCTAssertEqual(text, "10 公里内陪跑员还不多。附近人还不多。此刻没有人在同行，今天还没有跑完的。本市还没有陪跑员。", "\(role)")
            XCTAssertFalse(text.contains("0 位"), "\(role)：不念「0 位」")
            let card = XinghuoCopy.nearbyCard(snapshot, nearby: nearby, role: role, origin: shenzhenBay)
            XCTAssertNil(card.number, "\(role)：0 不当主角数字")
            XCTAssertEqual(card.headline, "10 公里内陪跑员还不多", "附近 0 位可能是后端把不足 3 位的大格压掉了，不说「还没有」")
        }
    }

    // MARK: - 本市 / 全国的摘要句

    func testCitySummaryNamesTheDensestDistrictAndWhereYouAre() {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        XCTAssertEqual(
            XinghuoCopy.citySummary(snapshot, metric: .volunteers, mine: nanshan, hasLocation: true),
            "深圳一共 86 位陪跑员、23 位跑者，每位跑者身边约有 4 位陪跑员。南山区陪跑员最多，22 位。你在南山区，这里有 22 位陪跑员。"
        )
        XCTAssertEqual(
            XinghuoCopy.citySummary(snapshot, metric: .runners, mine: nil, hasLocation: true),
            "深圳一共 86 位陪跑员、23 位跑者，每位跑者身边约有 4 位陪跑员。南山区跑者最多，6 位。",
            "换成跑者时「最多」说跑者；区界没查到（不知道你在哪个区）时不说「你在」"
        )
    }

    /// 不带坐标时 `city` 是 null：本市那档说清楚为什么看不到，而不是空着。
    /// 带了坐标仍是 null = 后端暂时归不到城市（高德失败等），不是没有人：不能说「还没有陪跑员」「还没有点亮」。
    func testCitySummaryExplainsAMissingCity() {
        let snapshot = XinghuoSnapshot.sample(.medium, around: nil)
        XCTAssertEqual(
            XinghuoCopy.citySummary(snapshot, metric: .volunteers, mine: nil, hasLocation: false),
            "还不知道你在哪座城市。打开定位后，才能看到本市各区的人数。全国不需要定位。"
        )
        let located = XinghuoCopy.citySummary(snapshot, metric: .volunteers, mine: nil, hasLocation: true)
        XCTAssertEqual(located, "暂时查不到你在哪座城市。过一会儿再来看看。全国的人数照常能看。")
        let card = XinghuoCopy.cityCard(snapshot, metric: .volunteers, mine: nil, selected: nil, districtCount: nil, hasLocation: true)
        XCTAssertEqual(card.headline, "暂时查不到你在哪座城市")
        XCTAssertNil(card.ranking, "查不到城市时没有排行")
        for text in [located, card.spokenLabel] {
            XCTAssertFalse(text.contains("还没有陪跑员"), "查不到城市不等于没有人：\(text)")
            XCTAssertFalse(text.contains("还没有点亮"), "查不到城市不等于没点亮：\(text)")
        }
    }

    /// 后端把本市不到 3 位实名跑者压成 0（backend#378 口径）：0 可能是「有一两位」，所以不说「还没有跑者」，也不出「本市跑者 0」那一格。
    func testZeroRunnersInACityAreNotCalledNone() throws {
        let base = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let city = try XCTUnwrap(base.city)
        let snapshot = XinghuoSnapshot(
            generatedAt: nil, nearby: base.nearby, activity: base.activity,
            city: .init(name: city.name, adcode: city.adcode, volunteers: 9, runners: 0, rankInNation: 6,
                        districts: city.districts.map { .init(name: $0.name, adcode: $0.adcode, lat: $0.lat, lng: $0.lng,
                                                              volunteers: $0.volunteers, runners: 0) }),
            nation: base.nation
        )
        XCTAssertEqual(XinghuoCopy.citySummary(snapshot, metric: .volunteers, mine: nil, hasLocation: true)
            .components(separatedBy: "。").first, "深圳一共 9 位陪跑员")
        let nearby = XinghuoCopy.nearbyCard(snapshot, nearby: try XCTUnwrap(snapshot.nearby), role: .blind, origin: shenzhenBay)
        XCTAssertEqual(nearby.tiles.map(\.label), ["本市陪跑员"])
        let runners = XinghuoCopy.cityCard(snapshot, metric: .runners, mine: nanshan, selected: nil, districtCount: 9, hasLocation: true)
        XCTAssertEqual(runners.eyebrow, "深圳 · 本市", "不能说「9 个区里 0 个有跑者」")
        XCTAssertEqual(runners.headline, "深圳的跑者人数暂不显示")
        XCTAssertEqual(runners.detail, "你在南山区", "跑者是 0 时不说「这里还没有跑者」")
        XCTAssertNil(runners.ranking)
    }

    /// 所在城市没有人时后端给的是人数为 0 的城市（不是 null）：这时才说「某某还没有陪跑员」。
    func testCityWithNobodySaysNotYet() {
        let snapshot = Self.emptySnapshot(withCity: true)
        XCTAssertEqual(XinghuoCopy.citySummary(snapshot, metric: .volunteers, mine: nil, hasLocation: true), "深圳还没有陪跑员。")
        let card = XinghuoCopy.cityCard(snapshot, metric: .volunteers, mine: nil, selected: nil, districtCount: nil, hasLocation: true)
        XCTAssertNil(card.number)
        XCTAssertEqual(card.headline, "深圳还没有陪跑员")
    }

    // MARK: - 本市 / 全国的卡片（设计稿 v3）

    /// 本市卡片：一句结论 + 前 4 个区；区数来自区界。数字对照设计稿 v3 正常数据那一屏。
    func testCityCardMatchesTheV3Design() throws {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let card = XinghuoCopy.cityCard(snapshot, metric: .volunteers, mine: nanshan, selected: nil, districtCount: 9, hasLocation: true)
        XCTAssertEqual(card.eyebrow, "深圳 · 9 个区里 9 个有陪跑员")
        XCTAssertEqual(card.headline, "南山区陪跑员最多，22 位")
        XCTAssertEqual(card.detail, "你在南山区，这里有 22 位陪跑员")
        XCTAssertEqual(card.footer, "此刻 3 对正在同行 · 今天 9 对跑完")
        let ranking = try XCTUnwrap(card.ranking)
        XCTAssertEqual(ranking.rows.map(\.area.name), ["南山区", "福田区", "宝安区", "龙华区"])
        XCTAssertEqual(ranking.rows.map { $0.area.count(.volunteers) }, [22, 16, 12, 10])
        XCTAssertEqual(ranking.maxCount, 22)
        XCTAssertEqual(ranking.mine, "440305")
    }

    /// 全国卡片：已点亮几座城市、几个省份 + 前 5 个省；你所在的省在第一行。数字对照设计稿 v3。
    func testNationCardMatchesTheV3Design() throws {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let card = XinghuoCopy.nationCard(snapshot, metric: .volunteers, selected: nil)
        XCTAssertEqual(card.eyebrow, "全国 · 广东排第 1，深圳在城市里排第 3")
        XCTAssertEqual(card.headline, "已点亮 24 座城市 · 20 个省份")
        XCTAssertEqual(card.footer, "全国 \(1204.formatted(.number)) 位陪跑员 · 318 位跑者")
        let rows = try XCTUnwrap(card.ranking?.rows)
        XCTAssertEqual(rows.map(\.area.name), ["广东", "北京", "上海", "江苏", "四川"])
        XCTAssertEqual(rows.map(\.rank), [1, 2, 2, 4, 5], "北京上海并列第 2")
        XCTAssertEqual(card.ranking?.mine, "44")
    }

    /// 「全部 N 个区 ›」：完整排行比卡片上列的多才出；展开后是全部有人的区 / 省，按名次排，「你」那一行在里面。
    func testShowAllListsTheWholeRankingOnlyWhenThereIsMore() throws {
        let medium = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let city = try XCTUnwrap(XinghuoCopy.cityCard(medium, metric: .volunteers, mine: nanshan, selected: nil,
                                                      districtCount: 9, hasLocation: true).ranking)
        XCTAssertEqual(city.showAllTitle, "全部 9 个区")
        XCTAssertEqual(city.all.count, 9, "展开后列出全部 9 个有人的区，不只是前 4 个")
        XCTAssertEqual(city.all.map(\.rank), city.all.map(\.rank).sorted(), "按名次排")
        XCTAssertTrue(city.all.contains { $0.area.adcode == city.mine }, "你那一行在完整排行里")
        let nation = try XCTUnwrap(XinghuoCopy.nationCard(medium, metric: .volunteers, selected: nil).ranking)
        XCTAssertEqual(nation.showAllTitle, "全部 20 个省份")
        XCTAssertEqual(nation.all.count, 20)

        // 人少时看跑者：全国只有北京、上海两个省级有跑者，卡片已经全列出来了，不出入口。
        let sparse = XinghuoSnapshot.sample(.sparse, around: shenzhenBay)
        let few = XinghuoCopy.nationCard(sparse, metric: .runners, selected: nil).ranking
        XCTAssertNil(few?.showAllTitle, "只有 \(few?.all.count ?? 0) 行，不超过 5 行时不出「全部」")
    }

    func testNationSummarySaysLitCitiesProvincesAndRank() {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        XCTAssertEqual(XinghuoCopy.nationSummary(snapshot, metric: .volunteers),
                       "全国一共 1204 位陪跑员、318 位跑者。已点亮 24 座城市、20 个省份。广东排第 1，深圳在城市里排第 3。")
        XCTAssertEqual(
            XinghuoCopy.nationSummary(XinghuoSnapshot.sample(.medium, around: nil), metric: .volunteers),
            "全国一共 1204 位陪跑员、318 位跑者。已点亮 24 座城市、20 个省份。",
            "不知道在哪座城市时不说排名"
        )
    }

    /// 排行每一行读屏念一句：名次、名字、人数、另一种人、是不是你那里。另一种人为 0：陪跑员说「还没有」，跑者不提。
    func testRankRowLabelsReadEachRowOnItsOwn() {
        let row = XinghuoRankRow(rank: 1, area: XinghuoAreaTotal(adcode: "440305", name: "南山区", volunteers: 22, runners: 6))
        XCTAssertEqual(XinghuoCopy.rowLabel(row, metric: .volunteers, isMine: true), "第 1 名，南山区，22 位陪跑员，跑者 6 位，你在这里")
        let noRunners = XinghuoRankRow(rank: 2, area: XinghuoAreaTotal(adcode: "440308", name: "盐田区", volunteers: 2, runners: 0))
        XCTAssertEqual(XinghuoCopy.rowLabel(noRunners, metric: .volunteers, isMine: false), "第 2 名，盐田区，2 位陪跑员",
                       "跑者 0 可能是后端压掉的一两位，不提")
        let noVolunteers = XinghuoRankRow(rank: 3, area: XinghuoAreaTotal(adcode: "440310", name: "坪山区", volunteers: 0, runners: 4))
        XCTAssertEqual(XinghuoCopy.rowLabel(noVolunteers, metric: .runners, isMine: false), "第 3 名，坪山区，4 位跑者，还没有陪跑员")
    }

    private var nanshan: XinghuoPlace { XinghuoPlace(adcode: "440305", name: "南山区") }

    // MARK: - 方向

    func testDensestDirectionUsesTheDeepestVolunteerArea() {
        func area(east: Double, north: Double, kind: XinghuoSnapshot.Kind = .volunteer, level: Int) -> XinghuoSnapshot.Area {
            let lat = shenzhenBay.latitude + north / XinghuoCopy.metersPerDegreeLatitude
            let lng = shenzhenBay.longitude + east / (XinghuoCopy.metersPerDegreeLatitude * cos(shenzhenBay.latitude * .pi / 180))
            return XinghuoSnapshot.Area(lat: lat, lng: lng, kind: kind, level: level)
        }
        // 最深的跑者片区在正北，最深的陪跑员片区在正东 —— 说的是陪跑员。
        let areas = [area(east: 0, north: 4000, kind: .runner, level: 3), area(east: 4000, north: 0, level: 3),
                     area(east: -4000, north: 0, level: 2)]
        XCTAssertEqual(XinghuoCopy.densestDirection(areas, from: shenzhenBay), "在你正东方向")
        XCTAssertEqual(XinghuoCopy.densestDirection([area(east: 100, north: 100, level: 2)], from: shenzhenBay), "就在你身边")
        XCTAssertNil(XinghuoCopy.densestDirection([area(east: 0, north: 4000, kind: .runner, level: 3)], from: shenzhenBay))
    }

    /// 后端格子约 3 公里（#1100 起陪跑员和跑者一样）：站在最密那一格里的人离格子中心最远约 2121 米（半个对角线）。
    /// 1500 米：旧的 1 公里格子阈值（707 米）会说「在你正东方向」，其实人就在那一格里。2500 米已经出了半个对角线，照说方向。
    func testDensestAreaWithinHalfAGridDiagonalIsBesideYou() {
        func east(_ meters: Double) -> [XinghuoSnapshot.Area] {
            let lng = shenzhenBay.longitude + meters / (XinghuoCopy.metersPerDegreeLatitude * cos(shenzhenBay.latitude * .pi / 180))
            return [XinghuoSnapshot.Area(lat: shenzhenBay.latitude, lng: lng, kind: .volunteer, level: 3)]
        }
        XCTAssertEqual(XinghuoCopy.nearbyMeters, 2121, accuracy: 1)
        XCTAssertEqual(XinghuoCopy.densestDirection(east(1500), from: shenzhenBay), "就在你身边")
        XCTAssertEqual(XinghuoCopy.densestDirection(east(2500), from: shenzhenBay), "在你正东方向")
    }

    // MARK: - 工具

    private static func emptySnapshot(withCity: Bool) -> XinghuoSnapshot {
        XinghuoSnapshot(
            generatedAt: nil,
            nearby: .init(radiusKm: 10, volunteers: 0, runners: 0, areas: []),
            activity: .init(pairsRunning: 0, completedToday: 0, kmToday: 0),
            city: withCity ? .init(name: "深圳", adcode: "440300", volunteers: 0, runners: 0, rankInNation: nil, districts: []) : nil,
            nation: .init(volunteers: 0, runners: 0, citiesLit: 0, cities: [])
        )
    }
}
