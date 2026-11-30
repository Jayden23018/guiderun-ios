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
        let initial = XinghuoRegionLayout.nationCamera(in: visible)
        XCTAssertEqual(initial.zoom, XinghuoRegionLayout.mapMinimumZoom)
        let limits = XinghuoRegionLayout.nationLimits(provinces: [], initial: initial)
        XCTAssertEqual(limits.zoom.lowerBound, XinghuoRegionLayout.mapMinimumZoom)
        XCTAssertEqual(initial.clamped(to: limits), initial)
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
