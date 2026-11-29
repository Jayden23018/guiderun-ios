import CoreLocation
import MAMapKit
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
            XCTAssertEqual(text, "10 公里内还没有陪跑员。附近人还不多。此刻没有人在同行，今天还没有跑完的。本市还没有陪跑员，也还没有跑者。", "\(role)")
            XCTAssertFalse(text.contains("0 位"), "\(role)：不念「0 位」")
            let card = XinghuoCopy.nearbyCard(snapshot, nearby: nearby, role: role, origin: shenzhenBay)
            XCTAssertNil(card.number, "\(role)：0 不当主角数字")
            XCTAssertEqual(card.headline, "10 公里内还没有陪跑员")
        }
    }

    // MARK: - 本市 / 全国的摘要句

    func testCitySummaryNamesTheDensestDistrictAndTheRatio() {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        XCTAssertEqual(
            XinghuoCopy.citySummary(snapshot, hasLocation: true),
            "深圳一共 86 位陪跑员、23 位跑者，每位跑者身边约有 4 位陪跑员。南山区陪跑员最多，22 位。"
        )
    }

    /// 不带坐标时 `city` 是 null：本市那档说清楚为什么看不到，而不是空着。带了坐标仍是 null = 这座城还没点亮。
    func testCitySummaryExplainsAMissingCity() {
        let snapshot = XinghuoSnapshot.sample(.medium, around: nil)
        XCTAssertEqual(
            XinghuoCopy.citySummary(snapshot, hasLocation: false),
            "还不知道你在哪座城市。打开定位后，才能看到本市各区的人数。全国不需要定位。"
        )
        XCTAssertEqual(
            XinghuoCopy.citySummary(snapshot, hasLocation: true),
            "你所在的城市还没有点亮。这里还没有陪跑员。可以先看看全国。"
        )
    }

    func testCityWithNobodySaysNotYet() {
        let snapshot = Self.emptySnapshot(withCity: true)
        XCTAssertEqual(XinghuoCopy.citySummary(snapshot, hasLocation: true), "深圳还没有陪跑员，也还没有跑者。")
        XCTAssertNil(XinghuoCopy.cityCard(snapshot, selected: nil, hasLocation: true).number)
    }

    func testNationSummaryCountsLitCitiesAndRank() {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        XCTAssertEqual(XinghuoCopy.nationSummary(snapshot), "全国一共 1204 位陪跑员、318 位跑者，已点亮 24 座城市，深圳排第 4。")
        XCTAssertEqual(
            XinghuoCopy.nationSummary(XinghuoSnapshot.sample(.medium, around: nil)),
            "全国一共 1204 位陪跑员、318 位跑者，已点亮 24 座城市。",
            "不知道在哪座城市时不说排名"
        )
    }

    func testSelectedDistrictCardShowsThatDistrict() throws {
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let nanshan = try XCTUnwrap(snapshot.city?.districts.first { $0.name == "南山区" })
        let card = XinghuoCopy.cityCard(snapshot, selected: nanshan, hasLocation: true)
        XCTAssertEqual(card.eyebrow, "深圳 · 南山区")
        XCTAssertEqual(card.number, nanshan.volunteers)
        XCTAssertEqual(card.detail, "还有 \(nanshan.runners) 位跑者 · 点别的柱子看其他区，点空白处回到全市")
    }

    // MARK: - 方向

    func testDensestDirectionUsesTheDeepestVolunteerArea() {
        func area(east: Double, north: Double, kind: XinghuoSnapshot.Kind = .volunteer, level: Int) -> XinghuoSnapshot.Area {
            let lat = shenzhenBay.latitude + north / XinghuoCopy.metersPerDegreeLatitude
            let lng = shenzhenBay.longitude + east / (XinghuoCopy.metersPerDegreeLatitude * cos(shenzhenBay.latitude * .pi / 180))
            return XinghuoSnapshot.Area(lat: lat, lng: lng, kind: kind, level: level)
        }
        // 最深的跑者片区在正北，最深的陪跑员片区在正东 —— 说的是陪跑员。
        let areas = [area(east: 0, north: 2000, kind: .runner, level: 3), area(east: 2000, north: 0, level: 3),
                     area(east: -2000, north: 0, level: 1)]
        XCTAssertEqual(XinghuoCopy.densestDirection(areas, from: shenzhenBay), "在你正东方向")
        XCTAssertEqual(XinghuoCopy.densestDirection([area(east: 100, north: 100, level: 2)], from: shenzhenBay), "就在你身边")
        XCTAssertNil(XinghuoCopy.densestDirection([area(east: 0, north: 2000, kind: .runner, level: 3)], from: shenzhenBay))
    }

    // MARK: - 绳：确定性的示意位置

    func testRopePositionsAreDeterministicAndStayInsideTheRing() {
        XCTAssertEqual(XinghuoRopes.pairs(count: 3), XinghuoRopes.pairs(count: 3))
        XCTAssertEqual(Array(XinghuoRopes.pairs(count: 5).prefix(3)), XinghuoRopes.pairs(count: 3),
                       "多一对时已有的绳不挪位置")
        XCTAssertEqual(XinghuoRopes.pairs(count: 100).count, XinghuoRopes.maxPairs)
        XCTAssertEqual(XinghuoRopes.pairs(count: -1).count, 0)
        for orbit in XinghuoRopes.pairs(count: XinghuoRopes.maxPairs) + XinghuoRopes.trails(count: XinghuoRopes.maxTrails) {
            for step in 0..<36 {
                let point = orbit.point(at: Double(step) / 36 * 2 * .pi)
                XCTAssertLessThanOrEqual(hypot(point.x, point.y), 0.95, "绳走出了附近那一圈")
            }
        }
    }

    /// 种子不能用 `String.hashValue`：它每次启动加盐，同一根绳会换位置。钉死一个常数。
    func testRopeSeedIsStableAcrossLaunches() {
        XCTAssertEqual(XinghuoRandom.fnv1a("volunteer-0-0"), 3_636_356_901_234_404_313)
    }

    // MARK: - 光柱

    func testPillarHeightsLeaveEmptyRegionsAsBareBases() {
        XCTAssertEqual(XinghuoPillarLayout.height(volunteers: 0, maxVolunteers: 50, maxHeight: 150), 0)
        XCTAssertEqual(XinghuoPillarLayout.height(volunteers: 50, maxVolunteers: 50, maxHeight: 150), 150)
        let small = XinghuoPillarLayout.height(volunteers: 1, maxVolunteers: 400, maxHeight: 150)
        XCTAssertGreaterThanOrEqual(small, XinghuoPillarLayout.minimumHeight, "一个人的柱子也要看得见")
        XCTAssertLessThan(small, 30)
    }

    func testPillarsLandInsideTheirRect() {
        let rect = CGRect(x: 20, y: 100, width: 340, height: 300)
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        let pillars = XinghuoPillarLayout.cityPillars(snapshot.city!.districts, in: rect, maxHeight: 120)
            + XinghuoPillarLayout.nationPillars(snapshot.nation.cities, in: rect, maxHeight: 120)
        for pillar in pillars {
            XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(pillar.base), "\(pillar.region.name) 落在 \(pillar.base)")
        }
    }

    // MARK: - 页面状态

    func testFailureShowsFailedWithoutFakeDataAndOfflineIsSeparate() async {
        let viewModel = XinghuoViewModel()
        await viewModel.load(using: FakeXinghuoService(result: .failure(APIError.unknown(statusCode: 404))), origin: shenzhenBay)
        XCTAssertEqual(viewModel.phase, .failed, "接口还没上线（404）时落到「加载失败」")
        XCTAssertNil(viewModel.card(role: .volunteer), "失败时不出任何数字")
        XCTAssertEqual(viewModel.overlay(canOpenSettings: false)?.action, .reload)

        await viewModel.load(using: FakeXinghuoService(result: .failure(APIError.networkError(URLError(.notConnectedToInternet)))),
                             origin: shenzhenBay)
        XCTAssertEqual(viewModel.phase, .offline)
        XCTAssertEqual(viewModel.summary(role: .blind, canOpenSettings: false), "现在没有网络。连上网络后再看。你的预约和陪跑不受影响。")
    }

    func testRefreshFailureKeepsTheLastSnapshot() async {
        let viewModel = XinghuoViewModel()
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        await viewModel.load(using: FakeXinghuoService(result: .success(snapshot)), origin: shenzhenBay)
        await viewModel.load(using: FakeXinghuoService(result: .failure(APIError.unknown(statusCode: 500))), origin: shenzhenBay)
        XCTAssertEqual(viewModel.snapshot, snapshot)
    }

    /// 没定位只挡「附近」，本市和全国照常（设计稿「没开定位」）。
    func testNoLocationOnlyBlocksNearby() async {
        let viewModel = XinghuoViewModel()
        await viewModel.load(using: FakeXinghuoService(result: .success(.sample(.medium, around: nil))), origin: nil)
        XCTAssertEqual(viewModel.overlay(canOpenSettings: true)?.action, .openSettings)
        XCTAssertNil(viewModel.overlay(canOpenSettings: false)?.action, "没被拒绝过就没有设置可去")
        viewModel.select(scope: .nation)
        XCTAssertNil(viewModel.overlay(canOpenSettings: true))
        XCTAssertEqual(viewModel.card(role: .blind)?.number, 1204)
        viewModel.select(scope: .city)
        XCTAssertEqual(viewModel.card(role: .blind)?.headline, "还不知道你在哪座城市")
    }

    func testReloadsWhenStaleOrWhenALocationArrives() async {
        let viewModel = XinghuoViewModel()
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(viewModel.needsLoad(origin: nil, now: start))
        await viewModel.load(using: FakeXinghuoService(result: .success(.sample(around: nil))), origin: nil, now: start)
        XCTAssertFalse(viewModel.needsLoad(origin: nil, now: start.addingTimeInterval(30)))
        XCTAssertTrue(viewModel.needsLoad(origin: shenzhenBay, now: start.addingTimeInterval(30)), "拿到定位后要重拉，附近那一档才有数")
        XCTAssertTrue(viewModel.needsLoad(origin: nil, now: start.addingTimeInterval(XinghuoViewModel.refreshInterval)))
    }

    /// 先发的不带坐标的请求后到：不能把带坐标的结果盖掉（附近那一档会退回「还不知道你在哪」）。
    func testAnOlderResponseArrivingLateDoesNotOverwriteTheNewerOne() async {
        let viewModel = XinghuoViewModel()
        let service = SlowWithoutLocationService()
        let first = Task { await viewModel.load(using: service, origin: nil) }
        try? await Task.sleep(nanoseconds: 20_000_000)
        await viewModel.load(using: service, origin: shenzhenBay)
        await first.value
        XCTAssertNotNil(viewModel.snapshot?.nearby, "后到的旧响应把带坐标的结果盖掉了")
        XCTAssertEqual(viewModel.origin?.latitude, shenzhenBay.latitude)
    }

    func testSelectingAPillarIsIgnoredInNearbyAndClearedOnScopeChange() async throws {
        let viewModel = XinghuoViewModel()
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        await viewModel.load(using: FakeXinghuoService(result: .success(snapshot)), origin: shenzhenBay)
        let district = try XCTUnwrap(snapshot.city?.districts.first)
        viewModel.select(region: district)
        XCTAssertNil(viewModel.selected, "附近范围没有柱子")
        viewModel.select(scope: .city)
        viewModel.select(region: district)
        XCTAssertEqual(viewModel.selected, district)
        viewModel.select(scope: .nation)
        XCTAssertNil(viewModel.selected)
    }

    // MARK: - 地图

    func testMapTypeFollowsColorScheme() {
        XCTAssertEqual(AMapContainer.mapType(isDark: true), .standardNight)
        XCTAssertEqual(AMapContainer.mapType(isDark: false), .standard)
    }

    /// 选缩放的公式和反算互为逆运算：3 公里那一圈正好落在要的点数上。
    func testZoomLevelPutsTheRingAtTheRequestedSize() {
        let zoom = XinghuoNearbyProjection.zoomLevel(radiusKm: 3, ringPoints: 140, latitude: 22.5)
        let metersPerPoint = XinghuoNearbyProjection.metersPerPoint(zoomLevel: zoom, latitude: 22.5)
        XCTAssertEqual(3000 / metersPerPoint, 140, accuracy: 0.01)
        XCTAssertGreaterThan(zoom, XinghuoNearbyProjection.zoomLevel(radiusKm: 10, ringPoints: 140, latitude: 22.5))
    }

    func testProjectionPutsNorthUpAndEastRight() {
        let projection = XinghuoNearbyProjection(origin: shenzhenBay, center: CGPoint(x: 200, y: 300), metersPerPoint: 10)
        let north = projection.point(for: CLLocationCoordinate2D(latitude: shenzhenBay.latitude + 1000 / XinghuoCopy.metersPerDegreeLatitude,
                                                                 longitude: shenzhenBay.longitude))
        XCTAssertEqual(north.x, 200, accuracy: 0.001)
        XCTAssertEqual(north.y, 200, accuracy: 0.001)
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

private struct FakeXinghuoService: XinghuoServing {
    let result: Result<XinghuoSnapshot, Error>

    func snapshot(latitude: Double?, longitude: Double?) async throws -> XinghuoSnapshot {
        try result.get()
    }
}

/// 不带坐标的请求慢 0.3 秒，带坐标的立刻回。
private struct SlowWithoutLocationService: XinghuoServing {
    func snapshot(latitude: Double?, longitude: Double?) async throws -> XinghuoSnapshot {
        guard let latitude, let longitude else {
            try await Task.sleep(nanoseconds: 300_000_000)
            return .sample(around: nil)
        }
        return .sample(around: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
    }
}
