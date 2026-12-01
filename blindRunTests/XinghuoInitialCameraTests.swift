import CoreLocation
import SwiftUI
import XCTest
@testable import blindRun

/// 星火页本市和全国刚打开时的镜头（负责人 2026-11-30：本市把自己所在的区放在最中间；全国铺高德底图，只显示中国）。
/// 区界用 `XinghuoCameraTests.cityGrid` 的 3×3 方框，数字可以手算。
@MainActor
final class XinghuoInitialCameraTests: XCTestCase {
    private let nanshan = CLLocationCoordinate2D(latitude: 22.52, longitude: 113.85)
    private let visible = CGRect(x: 16, y: 200, width: 361, height: 300)
    private var cityBounds: XinghuoBounds { XinghuoBounds(minLng: 113.7, maxLng: 114.6, minLat: 22.4, maxLat: 22.85) }

    private func assertSamePlace(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, line: UInt = #line) {
        XCTAssertEqual(a.latitude, b.latitude, accuracy: 1e-9, line: line)
        XCTAssertEqual(a.longitude, b.longitude, accuracy: 1e-9, line: line)
    }

    // MARK: - 本市取景：你所在的区放在最中间（负责人 2026-11-30）

    /// 3×3 方格里最西南那个区（经度 113.7–114.0，纬度 22.4–22.55）。
    private var southWest: XinghuoBounds { XinghuoBounds(minLng: 113.7, maxLng: 114.0, minLat: 22.4, maxLat: 22.55) }

    /// 你所在的区在可见区域正中，占一半：宽和高都不超过可见区域的一半，卡得紧的那一边不小于一半的 90%（缩放向下取到 0.1 级，约 7%）。
    /// 旧规则以你的坐标为中心、缩到装下全城，这个区只占约三分之一还偏在一角。
    func testCityCameraPutsYourDistrictInTheMiddleAtHalfTheVisibleArea() throws {
        let camera = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: southWest, origin: nanshan, in: visible))
        let projection = camera.projection(in: visible)
        let topLeft = projection.point(for: CLLocationCoordinate2D(latitude: southWest.maxLat, longitude: southWest.minLng))
        let bottomRight = projection.point(for: CLLocationCoordinate2D(latitude: southWest.minLat, longitude: southWest.maxLng))
        XCTAssertEqual((topLeft.x + bottomRight.x) / 2, visible.midX, accuracy: 0.01)
        XCTAssertEqual((topLeft.y + bottomRight.y) / 2, visible.midY, accuracy: 0.01)
        let widthShare = (bottomRight.x - topLeft.x) / visible.width
        let heightShare = (bottomRight.y - topLeft.y) / visible.height
        XCTAssertLessThanOrEqual(max(widthShare, heightShare), 0.5 + 1e-6)
        XCTAssertGreaterThan(max(widthShare, heightShare), 0.45, "这个区只占可见区域的 \(max(widthShare, heightShare))")
    }

    /// 区和城市一样大（不设区的城市）：不比「整座城市刚好放满」更小，就是整座城市居中放满。
    func testCityCameraNeverZoomsOutBeyondTheWholeCity() throws {
        let camera = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: cityBounds, origin: nanshan, in: visible))
        let fit = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        XCTAssertEqual(camera.zoom, fit.zoomLevel)
        assertSamePlace(camera.center, fit.center)
    }

    /// 区带着离岛：取景按你站的那一块，不按整个区（南山区带着内伶仃岛，按整个区取景中心会落到海上）。
    func testBlockBoundsFollowTheBlockYouStandIn() throws {
        let mainland = [113.9, 22.5, 114.0, 22.5, 114.0, 22.6, 113.9, 22.6]
        let island = [113.70, 22.40, 113.72, 22.40, 113.72, 22.42, 113.70, 22.42]
        let district = XinghuoBoundary(adcode: "440305", name: "南山区", centerLat: 22.55, centerLng: 113.95, rings: [island, mainland])
        let onMainland = try XCTUnwrap(district.blockBounds(containing: CLLocationCoordinate2D(latitude: 22.55, longitude: 113.95)))
        XCTAssertEqual(onMainland, XinghuoBounds(minLng: 113.9, maxLng: 114.0, minLat: 22.5, maxLat: 22.6))
        // 你在岛上：按岛取景。
        let onIsland = try XCTUnwrap(district.blockBounds(containing: CLLocationCoordinate2D(latitude: 22.41, longitude: 113.71)))
        XCTAssertEqual(onIsland, XinghuoBounds(minLng: 113.70, maxLng: 113.72, minLat: 22.40, maxLat: 22.42))
        // 不知道你在哪一块：取最大的。
        XCTAssertEqual(district.blockBounds(containing: nil), onMainland)
        // 名字也跟着你站的那一块：你在岛上时不写到大陆那块上（那里可能在画外）。
        let label = district.labelCoordinate(near: CLLocationCoordinate2D(latitude: 22.41, longitude: 113.71))
        XCTAssertEqual(label.longitude, 113.71, accuracy: 1e-6)
        XCTAssertEqual(label.latitude, 22.41, accuracy: 1e-6)
        XCTAssertEqual(district.labelCoordinate.longitude, 113.95, accuracy: 1e-6)
    }

    /// 你不在这座城市的任何一个区里（海上、定位漂到邻市）：整座城市居中放满，不以你的坐标为中心。
    func testCityCameraFitsTheWholeCityWhenYouAreInNoDistrict() throws {
        let offshore = CLLocationCoordinate2D(latitude: 22.35, longitude: 113.65)
        let camera = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: nil, origin: offshore, in: visible))
        let fit = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        XCTAssertEqual(camera.zoom, fit.zoomLevel)
        assertSamePlace(camera.center, fit.center)
    }

    /// 区界查完后，视图模型给出你所在区的范围；没查完时不给（查到一半时你所在的区可能还没到，镜头会先对到别处）。
    func testViewModelReportsYourDistrictOnlyAfterBoundariesFinish() async {
        let model = XinghuoViewModel()
        await model.load(using: FixedSnapshotService(snapshot: .sampleFewPlaces(around: nanshan)), origin: nanshan)
        XCTAssertNil(model.mineDistrictBounds)
        await model.loadBoundaries(using: RecordingBoundaryProvider(districts: XinghuoCameraTests.cityGrid, complete: true))
        XCTAssertEqual(model.mineDistrictBounds, southWest)
    }

    func testCityCameraWithoutLocationFitsTheWholeCity() throws {
        let camera = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: nil, origin: nil, in: visible))
        let fit = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        XCTAssertEqual(camera.zoom, fit.zoomLevel)
        assertSamePlace(camera.center, fit.center)
    }

    /// 全国铺了高德底图：镜头不能比高德的最小缩放级别还小，不然底图停在最小级别，画在上面的「你」和点选对不上。
    /// 窄屏（可见区域 320pt 宽）「刚好放满」不到 3 级，要停在 3 级；拖动缩放的下限也不低于 3 级。
    func testNationCameraNeverGoesBelowTheMapMinimumZoom() {
        let visible = CGRect(x: 16, y: 200, width: 320, height: 300)
        XCTAssertLessThan(XinghuoMercatorProjection.fitting(XinghuoRegionLayout.nationBounds, in: visible).zoomLevel,
                          XinghuoRegionLayout.mapMinimumZoom)
        let initial = XinghuoRegionLayout.nationWideCamera(in: visible)
        XCTAssertEqual(initial.zoom, XinghuoRegionLayout.mapMinimumZoom)
        let limits = XinghuoRegionLayout.nationLimits(provinces: [], initial: initial, wide: initial)
        XCTAssertEqual(limits.zoom.lowerBound, XinghuoRegionLayout.mapMinimumZoom)
        XCTAssertEqual(initial.clamped(to: limits), initial)
    }

    // MARK: - 全国取景：只框住有人的那一片（负责人 2026-12-01 选的方向 A）

    private let shenzhen = CLLocationCoordinate2D(latitude: 22.5, longitude: 114.1)
    private let beijing = CLLocationCoordinate2D(latitude: 39.9, longitude: 116.4)
    private let shanghai = CLLocationCoordinate2D(latitude: 31.2, longitude: 121.5)
    private let chengdu = CLLocationCoordinate2D(latitude: 30.7, longitude: 104.1)

    /// 深圳、北京、上海、成都有人：四座城市都在可见区域里，缩放比「整个中国放满」至少大 0.8 级（画面约 1.7 倍；
    /// 这块 361×300 的可见区域上实际是 0.9 级，广东从 42 点宽变成 79 点）。只把镜头中心挪到东部、不放大的实现过不了后一条。
    func testNationCameraFramesOnlyTheCitiesWithPeople() {
        let places = [shenzhen, beijing, shanghai, chengdu]
        let camera = XinghuoRegionLayout.nationCamera(places: places, in: visible)
        let projection = camera.projection(in: visible)
        for place in places {
            XCTAssertTrue(visible.contains(projection.point(for: place)), "\(place) 出了可见区域")
        }
        XCTAssertGreaterThanOrEqual(camera.zoom, XinghuoRegionLayout.nationWideCamera(in: visible).zoom + 0.8)
    }

    /// 没有城市有人：退回整个中国。
    func testNationCameraWithoutPlacesShowsTheWholeCountry() {
        XCTAssertEqual(XinghuoRegionLayout.nationCamera(places: [], in: visible), XinghuoRegionLayout.nationWideCamera(in: visible))
    }

    /// 只有一座城市：框收成一个点，放大停在比整个中国大 2 级，这座城市在可见区域正中。
    func testNationCameraWithOneCityStopsTwoLevelsAboveTheWholeCountry() {
        let camera = XinghuoRegionLayout.nationCamera(places: [shenzhen], in: visible)
        XCTAssertEqual(camera.zoom, XinghuoRegionLayout.nationWideCamera(in: visible).zoom + XinghuoRegionLayout.nationFrameZoomInAllowance)
        assertSamePlace(camera.center, shenzhen)
    }

    /// 城市贴着中国四个角：加上留白后框比整个中国还大，这时停在「看全国」那一级，不更小。
    /// 用平板大小的可见区域：这里「整个中国放满」高于高德最小级别 3，少了下限的实现会算出更小的值。
    func testNationCameraNeverZoomsOutPastTheWholeCountry() {
        let tablet = CGRect(x: 16, y: 200, width: 700, height: 600)
        let corners = [CLLocationCoordinate2D(latitude: 52.9, longitude: 73.1), CLLocationCoordinate2D(latitude: 18.1, longitude: 134.9)]
        let wide = XinghuoRegionLayout.nationWideCamera(in: tablet)
        XCTAssertGreaterThan(wide.zoom, XinghuoRegionLayout.mapMinimumZoom)
        XCTAssertEqual(XinghuoRegionLayout.nationCamera(places: corners, in: tablet).zoom, wide.zoom)
    }

    /// 人在国外（洛杉矶）：你的位置不算进取景框，镜头还是框住国内有人的城市，中心在中国范围里。
    func testNationCameraIgnoresPlacesOutsideChina() {
        let losAngeles = CLLocationCoordinate2D(latitude: 34.05, longitude: -118.24)
        let cities = [shenzhen, beijing, shanghai, chengdu]
        XCTAssertEqual(XinghuoRegionLayout.nationCamera(places: cities + [losAngeles], in: visible),
                       XinghuoRegionLayout.nationCamera(places: cities, in: visible))
        XCTAssertEqual(XinghuoRegionLayout.nationCamera(places: [losAngeles], in: visible), XinghuoRegionLayout.nationWideCamera(in: visible))
    }

    /// 初始镜头只框有人的那一片，但能缩回去看整个中国：缩放下限按整个中国算，不按初始镜头算。
    func testNationLimitsLetTheFramedCameraZoomBackOutToTheWholeCountry() {
        let visible = CGRect(x: 16, y: 200, width: 700, height: 600)
        let wide = XinghuoRegionLayout.nationWideCamera(in: visible)
        let initial = XinghuoRegionLayout.nationCamera(places: [shenzhen, beijing, shanghai, chengdu], in: visible)
        let limits = XinghuoRegionLayout.nationLimits(provinces: [], initial: initial, wide: wide)
        XCTAssertGreaterThan(initial.zoom, wide.zoom)
        XCTAssertTrue(limits.zoom.contains(wide.zoom))
        XCTAssertTrue(limits.zoom.contains(initial.zoom))
    }

    /// 地图上色用的档位（`tiers`）和写字用的是同一份：南山 4 档、福田 3 档、光明 1 档；全国按省相加后分档，没有人的省不在里面。
    func testViewModelTiersMatchTheRegionsDrawn() async throws {
        let model = XinghuoViewModel()
        await model.load(using: FixedSnapshotService(snapshot: .sample(.medium, around: nanshan)), origin: nanshan)
        await model.loadBoundaries(using: RecordingBoundaryProvider(districts: XinghuoCameraTests.cityGrid, complete: true))
        let city = model.tiers(.city)
        XCTAssertEqual(city["440305"], 4)
        XCTAssertEqual(city["440304"], 3)
        XCTAssertEqual(city["440311"], 1)
        let nation = model.tiers(.nation)
        XCTAssertEqual(nation["44"], 4, "广东最多")
        XCTAssertNil(nation["65"], "新疆没有人，不上色")
        XCTAssertTrue(model.tiers(.nearby).isEmpty)
    }

    /// 初始镜头本身在拖动和缩放的范围里，不会一碰就跳：你所在的区居中时、区界没查完以你为中心时（你可能站在海边、外接框外），
    /// 还有城市很大而区很小时（初始镜头比「整座城市放满再放大 4 级」还大）。
    func testCityLimitsContainTheInitialCamera() throws {
        let corner = CLLocationCoordinate2D(latitude: 22.41, longitude: 113.71)
        let initial = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: southWest, origin: corner, in: visible))
        let limits = XinghuoRegionLayout.cityLimits(cityBounds: cityBounds, initial: initial, in: visible)
        XCTAssertEqual(initial.clamped(to: limits), initial)
        let offshore = CLLocationCoordinate2D(latitude: 22.35, longitude: 113.65)
        let pending = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: nil, district: nil, origin: offshore, in: visible))
        XCTAssertEqual(pending.clamped(to: XinghuoRegionLayout.cityLimits(cityBounds: nil, initial: pending, in: visible)), pending)
        let tiny = XinghuoBounds(minLng: 114.0, maxLng: 114.005, minLat: 22.6, maxLat: 22.605)
        let deep = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: tiny, origin: corner, in: visible))
        let fit = XinghuoMercatorProjection.fitting(cityBounds, in: visible).zoomLevel
        XCTAssertGreaterThan(deep.zoom, fit + XinghuoRegionLayout.cityZoomInAllowance)
        XCTAssertEqual(deep.clamped(to: XinghuoRegionLayout.cityLimits(cityBounds: cityBounds, initial: deep, in: visible)), deep)
    }
}
