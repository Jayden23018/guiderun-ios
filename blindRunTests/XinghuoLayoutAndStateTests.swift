import CoreLocation
import MAMapKit
import XCTest
@testable import blindRun

/// 星火页的布局与页面状态：绳、本市 / 全国的取景与投影，以及 `XinghuoViewModel` 的加载、失败、选中、区界。
/// 文案与解码在 `XinghuoSnapshotTests`（拆开是因为一个类超过 SwiftLint 的 250 行上限）。
@MainActor
final class XinghuoLayoutAndStateTests: XCTestCase {
    private let shenzhenBay = CLLocationCoordinate2D(latitude: 22.5159, longitude: 113.9446)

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

    // MARK: - 本市 / 全国的取景

    /// 区界查到了就按区界取景；没查到按各区代表点，四周补一圈（只有一个区时外接框不能退化成一个点）。
    func testCityBoundsPreferDistrictOutlinesOverRepresentativePoints() throws {
        let square = XinghuoBoundary(adcode: "440305", name: "南山区", centerLat: 22.5, centerLng: 113.9,
                                     rings: [[113.8, 22.4, 114.0, 22.4, 114.0, 22.6, 113.8, 22.6]])
        let fromOutline = try XCTUnwrap(XinghuoRegionLayout.cityBounds(boundaries: [square], districts: []))
        XCTAssertEqual(fromOutline.minLng, 113.8, accuracy: 1e-9, "有区界时不该再补边")
        XCTAssertEqual(fromOutline.maxLat, 22.6, accuracy: 1e-9)
        let district = XinghuoSnapshot.Region(name: "南山区", adcode: "440305", lat: 22.5, lng: 113.9, volunteers: 3, runners: 0)
        let fromPoint = try XCTUnwrap(XinghuoRegionLayout.cityBounds(boundaries: [], districts: [district]))
        XCTAssertEqual(fromPoint.maxLng - fromPoint.minLng, 2 * XinghuoRegionLayout.cityPadding, accuracy: 1e-9,
                       "只有一个代表点时框不能是一个点")
        XCTAssertNil(XinghuoRegionLayout.cityBounds(boundaries: [], districts: []))
    }

    /// 区界按取景投下来，整个落在地图那一块里（和高德底图同一套投影）。
    func testDistrictOutlineProjectsInsideTheMapRect() {
        let size = CGSize(width: 393, height: 852)
        let rect = XinghuoRegionLayout.mapRect(in: size)
        let outline = XinghuoBoundary(adcode: "440300", name: "深圳", centerLat: 22.6, centerLng: 114.1,
                                      rings: [[113.75, 22.4, 114.6, 22.45, 114.55, 22.85, 113.8, 22.8]])
        let projection = XinghuoMercatorProjection.fitting(XCTUnwrapBounds(outline), in: rect)
        for point in XinghuoRegionLayout.screenRings(outline, projection: projection).joined() {
            XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(point), "区界点落在地图块外：\(point)")
        }
    }

    private func XCTUnwrapBounds(_ boundary: XinghuoBoundary) -> XinghuoBounds {
        boundary.bounds ?? XinghuoRegionLayout.nationBounds
    }

    // MARK: - 本市 / 全国的投影（和高德底图同一套 Web Mercator）

    /// 框的中心落在锚点上，北在上、东在右；框的四角都在 `rect` 里。
    func testMercatorFitCentersTheBoundsWithNorthUpAndEastRight() {
        let rect = CGRect(x: 28, y: 280, width: 310, height: 260)
        let bounds = XinghuoBounds(minLng: 113.75, maxLng: 114.6, minLat: 22.45, maxLat: 22.85)
        let projection = XinghuoMercatorProjection.fitting(bounds, in: rect)
        let northWest = projection.point(for: CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.minLng))
        let southEast = projection.point(for: CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.maxLng))
        XCTAssertEqual((northWest.x + southEast.x) / 2, rect.midX, accuracy: 0.01)
        XCTAssertEqual((northWest.y + southEast.y) / 2, rect.midY, accuracy: 0.01)
        XCTAssertLessThan(northWest.x, southEast.x, "西边该在左")
        XCTAssertLessThan(northWest.y, southEast.y, "北边该在上")
        XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(northWest))
        XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(southEast))
        // 手算：宽 0.85° 占世界 1/423.5，310pt 装下要 2^z·256 ≈ 131294 → z ≈ 9.0025；高方向能到 9.7，取小的，再向下取到 0.1 级。
        XCTAssertEqual(projection.zoomLevel, 9.0, accuracy: 0.001, "一座城该缩放到市一级，不是全国")
    }

    /// 真实屏幕上全国那一档按框算的缩放小于 3，被抬到 3、两边各溢出一点；「你在深圳」那个点和各城市仍要都在屏幕里。
    func testNationCitiesStayOnScreenAtTheRealScreenSize() {
        let size = CGSize(width: 393, height: 852)
        let projection = XinghuoMercatorProjection.fitting(XinghuoRegionLayout.nationBounds, in: XinghuoRegionLayout.mapRect(in: size))
        XCTAssertEqual(projection.zoomLevel, XinghuoMercatorProjection.minimumZoomLevel, "这个尺寸下全国该触到最小缩放")
        for city in XinghuoSnapshot.sample(.medium, around: shenzhenBay).nation.cities {
            let point = projection.point(for: CLLocationCoordinate2D(latitude: city.lat, longitude: city.lng))
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(point), "\(city.name) 落在屏幕外：\(point)")
        }
    }

    /// 屏幕装不下全国时，地图停在最小缩放级别，不能算出比它还小的值（高德不认）。
    func testFitNeverZoomsOutPastTheMapMinimum() {
        let projection = XinghuoMercatorProjection.fitting(XinghuoRegionLayout.nationBounds, in: CGRect(x: 0, y: 0, width: 120, height: 90))
        XCTAssertEqual(projection.zoomLevel, XinghuoMercatorProjection.minimumZoomLevel)
    }

    /// 地图回报的比例尺反算回缩放级别，和选缩放的公式互为逆运算。
    func testZoomFromTheReportedScaleInvertsTheFormula() {
        let metersPerPoint = XinghuoNearbyProjection.metersPerPoint(zoomLevel: 10.3, latitude: 31.2)
        XCTAssertEqual(XinghuoMercatorProjection.zoomLevel(metersPerPoint: metersPerPoint, latitude: 31.2), 10.3, accuracy: 0.0001)
    }

    func testWorldCoordinatesRoundTrip() {
        for coordinate in [shenzhenBay, CLLocationCoordinate2D(latitude: 45.8, longitude: 126.6), CLLocationCoordinate2D(latitude: 18.2, longitude: 109.5)] {
            let back = XinghuoMercatorProjection.coordinate(world: XinghuoMercatorProjection.world(coordinate))
            XCTAssertEqual(back.latitude, coordinate.latitude, accuracy: 1e-9)
            XCTAssertEqual(back.longitude, coordinate.longitude, accuracy: 1e-9)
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

    func testSelectingARegionIsIgnoredInNearbyAndClearedOnScopeChange() async throws {
        let viewModel = XinghuoViewModel()
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        await viewModel.load(using: FakeXinghuoService(result: .success(snapshot)), origin: shenzhenBay)
        let district = try XCTUnwrap(snapshot.city?.districts.first?.adcode)
        viewModel.select(adcode: district)
        XCTAssertNil(viewModel.selected, "附近范围没有区可点")
        viewModel.select(scope: .city)
        viewModel.select(adcode: district)
        XCTAssertEqual(viewModel.selected, district)
        viewModel.select(scope: .nation)
        XCTAssertNil(viewModel.selected, "切范围清掉点中的区")
    }

    /// 区界查到后，用请求坐标判出你在哪个区，卡片和摘要句都说「你在南山区」；换陪跑员 / 跑者不重置范围。
    func testBoundariesResolveTheDistrictYouAreIn() async throws {
        let viewModel = XinghuoViewModel()
        let snapshot = XinghuoSnapshot.sample(.medium, around: shenzhenBay)
        await viewModel.load(using: FakeXinghuoService(result: .success(snapshot)), origin: shenzhenBay)
        await viewModel.loadBoundaries(using: FakeBoundaryProvider())
        XCTAssertEqual(viewModel.mineDistrict?.adcode, "440305", "深圳湾的坐标该落在南山区的框里")
        viewModel.select(scope: .city)
        let card = try XCTUnwrap(viewModel.card(role: .blind))
        XCTAssertEqual(card.ranking?.mine, "440305")
        XCTAssertTrue(card.eyebrow.contains("2 个区里"), "区数来自区界：\(card.eyebrow)")
        XCTAssertTrue(viewModel.summary(role: .blind, canOpenSettings: false).contains("你在南山区"))
        viewModel.select(metric: .runners)
        XCTAssertEqual(viewModel.scope, .city)
        XCTAssertEqual(viewModel.card(role: .blind)?.ranking?.metric, .runners)
    }

    /// 省界查到一半断网：已经到的留着，但下次进页面要重查，不能因为「已经有几个省」就再也不查。
    func testHalfLoadedProvincesAreRetried() async {
        let viewModel = XinghuoViewModel()
        await viewModel.load(using: FakeXinghuoService(result: .success(.sample(.medium, around: shenzhenBay))), origin: shenzhenBay)
        let provider = FlakyProvinceProvider()
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(viewModel.provinceBoundaries.count, 1, "失败前到的那个省留着")
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(provider.provinceCalls, 2, "半截失败后下次要重查")
        XCTAssertEqual(viewModel.provinceBoundaries.count, 2)
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(provider.provinceCalls, 2, "查齐之后不再查")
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

/// 两个方框当区界：南山（含深圳湾那个坐标）和福田；省界给广东一个大框。
@MainActor
private final class FakeBoundaryProvider: XinghuoBoundaryProviding {
    func districts(ofCity cityAdcode: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> [XinghuoBoundary] {
        [
            XinghuoBoundary(adcode: "440305", name: "南山区", centerLat: 22.53, centerLng: 113.93,
                            rings: [[113.85, 22.45, 113.99, 22.45, 113.99, 22.6, 113.85, 22.6]]),
            XinghuoBoundary(adcode: "440304", name: "福田区", centerLat: 22.54, centerLng: 114.05,
                            rings: [[113.99, 22.5, 114.1, 22.5, 114.1, 22.6, 113.99, 22.6]]),
        ]
    }

    func provinces(onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> [XinghuoBoundary] {
        [XinghuoBoundary(adcode: "440000", name: "广东省", centerLat: 23.1, centerLng: 113.3,
                         rings: [[109.6, 20.2, 117.3, 20.2, 117.3, 25.5, 109.6, 25.5]])]
    }
}

/// 第一次查省界：回报一个省后失败；第二次查齐两个。
@MainActor
private final class FlakyProvinceProvider: XinghuoBoundaryProviding {
    private(set) var provinceCalls = 0
    private let square = [109.6, 20.2, 117.3, 20.2, 117.3, 25.5, 109.6, 25.5]

    func districts(ofCity cityAdcode: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> [XinghuoBoundary] {
        []
    }

    func provinces(onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> [XinghuoBoundary] {
        provinceCalls += 1
        let guangdong = XinghuoBoundary(adcode: "440000", name: "广东省", centerLat: 23, centerLng: 113, rings: [square])
        if provinceCalls == 1 {
            onProgress([guangdong])
            throw XinghuoBoundaryError.failed("断网")
        }
        return [guangdong, XinghuoBoundary(adcode: "450000", name: "广西壮族自治区", centerLat: 23, centerLng: 108, rings: [square])]
    }
}
