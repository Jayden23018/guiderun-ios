import CoreLocation
import SwiftUI
import XCTest
@testable import blindRun

/// 星火页「本市」「全国」真机四个问题（负责人 2026-11-30，backend#378）：
/// 只画了有人的区、取景偏、全国露出别国、不能拖。区界和省界用方框代替，数字可以手算。
@MainActor
final class XinghuoCameraTests: XCTestCase {
    private let nanshan = CLLocationCoordinate2D(latitude: 22.52, longitude: 113.85)
    private let visible = CGRect(x: 16, y: 200, width: 361, height: 300)

    /// 九个区排成 3×3（经度 113.7–114.6，纬度 22.4–22.85）。宝安、南山在最西边那一列。
    static let cityGrid: [XinghuoBoundary] = {
        let codes = [["440305", "440304", "440303"], ["440306", "440309", "440307"], ["440311", "440310", "440308"]]
        let lngs = [113.7, 114.0, 114.3, 114.6]
        let lats = [22.4, 22.55, 22.7, 22.85]
        return (0..<3).flatMap { row in
            (0..<3).map { column in
                XinghuoBoundary(adcode: codes[row][column], name: "区\(row)\(column)",
                                centerLat: (lats[row] + lats[row + 1]) / 2, centerLng: (lngs[column] + lngs[column + 1]) / 2,
                                rings: [[lngs[column], lats[row], lngs[column + 1], lats[row],
                                         lngs[column + 1], lats[row + 1], lngs[column], lats[row + 1]]])
            }
        }
    }()

    private var cityBounds: XinghuoBounds { XinghuoBounds(minLng: 113.7, maxLng: 114.6, minLat: 22.4, maxLat: 22.85) }

    private func assertSamePlace(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, line: UInt = #line) {
        XCTAssertEqual(a.latitude, b.latitude, accuracy: 1e-9, line: line)
        XCTAssertEqual(a.longitude, b.longitude, accuracy: 1e-9, line: line)
    }

    // MARK: - 问题 2：没人的区也要画

    /// 接口只给两个区（契约：只列有人的），区界有九个：九个都画，七个是灰色（0 档），名字照写。
    func testEveryDistrictIsDrawnWhenTheAPIListsOnlyTwo() throws {
        let city = try XCTUnwrap(XinghuoSnapshot.sampleFewPlaces(around: nanshan).city)
        let projection = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        let regions = XinghuoScene.cityRegions(Self.cityGrid, city: city, metric: .volunteers, projection: projection)
        XCTAssertEqual(regions.count, 9)
        XCTAssertEqual(Set(regions.filter { $0.tier > 0 }.map(\.code)), ["440305", "440306"])
        XCTAssertEqual(regions.filter { $0.tier == 0 }.count, 7, "没人的区该是灰色那一档")
        XCTAssertTrue(regions.allSatisfy { !$0.path.isEmpty && !$0.name.isEmpty })
    }

    /// 分档的最大值是各区里最多的那个（南山 22），不是全市总数（86）。全市总数只给不设区、整座城市一块边界的城市用。
    /// 2026-11-30 调度会话验收时发现：全市总数被当成一个「区」并进来，南山只到 2 档，其余全是最浅一档。
    func testCityTiersUseTheBusiestDistrictNotTheCityTotal() throws {
        let city = try XCTUnwrap(XinghuoSnapshot.sample(.medium, around: nanshan).city)
        let projection = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        let tiers = Dictionary(uniqueKeysWithValues: XinghuoScene.cityRegions(Self.cityGrid, city: city, metric: .volunteers,
                                                                              projection: projection).map { ($0.code, $0.tier) })
        XCTAssertEqual(tiers["440305"], 4, "南山 22 是最多的，该是最深一档")
        XCTAssertEqual(tiers["440304"], 3, "福田 16：ceil(16/22×4) = 3")
        XCTAssertEqual(tiers["440311"], 1, "光明 3：ceil(3/22×4) = 1")
    }

    /// 不设区的城市（东莞）：区界只有城市自己一块，按全市的数上色。
    func testACityWithoutDistrictsIsColouredByTheCityTotal() {
        let whole = XinghuoBoundary(adcode: "441900", name: "东莞市", centerLat: 23.0, centerLng: 113.75,
                                    rings: [[113.5, 22.7, 114.2, 22.7, 114.2, 23.2, 113.5, 23.2]])
        let city = XinghuoSnapshot.City(name: "东莞", adcode: "441900", volunteers: 7, runners: 0, rankInNation: 5, districts: [])
        let projection = XinghuoMercatorProjection.fitting(XinghuoBounds(minLng: 113.5, maxLng: 114.2, minLat: 22.7, maxLat: 23.2), in: visible)
        let regions = XinghuoScene.cityRegions([whole], city: city, metric: .volunteers, projection: projection)
        XCTAssertEqual(regions.map(\.tier), [4])
        XCTAssertEqual(regions.map(\.count), [7])
    }

    /// 全国只有三座城市有人：34 个省级区都画，只有这三座城市所在的省上色。
    func testEveryProvinceIsDrawnWhenOnlyThreeCitiesHavePeople() {
        let snapshot = XinghuoSnapshot.sampleFewPlaces(around: nanshan)
        let provinces = XinghuoChoropleth.provinceNames.keys.sorted().enumerated().map { index, code in
            let lng = 75 + Double(index % 8) * 7, lat = 20 + Double(index / 8) * 7
            return XinghuoBoundary(adcode: code + "0000", name: code, centerLat: lat + 3, centerLng: lng + 3,
                                   rings: [[lng, lat, lng + 6, lat, lng + 6, lat + 6, lng, lat + 6]])
        }
        let projection = XinghuoRegionLayout.nationCamera(in: visible).projection(in: visible)
        let regions = XinghuoScene.nationRegions(provinces, cities: snapshot.nation.cities, metric: .volunteers,
                                                 projection: projection, me: nil)
        XCTAssertEqual(regions.count, XinghuoChoropleth.provinceNames.count)
        XCTAssertGreaterThanOrEqual(regions.count, 34)
        XCTAssertEqual(Set(regions.filter { $0.tier > 0 }.map(\.code)), ["44", "11", "51"])
    }

    // MARK: - 问题 2 的真实原因：取景按接口的区列表收紧，区界一直查不完

    /// 区界还没查完时，取景不能按接口的区列表收紧：旧代码按宝安、南山两个代表点外扩 0.025° 取景，只看得见约 11 公里，
    /// 别的区全在画外（真机上「只有宝安和南山有框」）。现在以你为中心先看约 40 公里。
    func testCityCameraIsNotFramedOnTheAPIDistrictListWhileBoundariesLoad() throws {
        let camera = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: nil, district: nil, origin: nanshan, in: visible))
        assertSamePlace(camera.center, nanshan)
        let widthKm = Double(visible.width) * XinghuoNearbyProjection.metersPerPoint(zoomLevel: camera.zoom, latitude: nanshan.latitude) / 1000
        XCTAssertGreaterThanOrEqual(widthKm, 30, "区界没查完时视野只有 \(widthKm) 公里")
    }

    /// 有区查失败（超了每秒次数、网络抖一下）：已经到的区照画，城市范围照样定下来，镜头不会一直停在「没查完」。
    /// 卡片的「9 个区里」只在查齐时说。
    func testCityExtentSettlesEvenWhenSomeDistrictsFail() async throws {
        let viewModel = XinghuoViewModel()
        await viewModel.load(using: FixedSnapshotService(snapshot: .sampleFewPlaces(around: nanshan)), origin: nanshan)
        let provider = RecordingBoundaryProvider(districts: Array(Self.cityGrid.prefix(7)), complete: false)
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(viewModel.cityBoundaries.count, 7)
        XCTAssertNotNil(viewModel.cityExtent, "缺两个区也要定下城市范围")
        XCTAssertFalse(viewModel.cityBoundariesComplete)
        viewModel.select(scope: .city)
        let eyebrow = try XCTUnwrap(viewModel.card(role: .blind)?.eyebrow)
        XCTAssertFalse(eyebrow.contains("个区里"), "没查齐时不说一共几个区：\(eyebrow)")
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(provider.events.filter { $0 == "districts-start" }.count, 2, "没查齐的城市下次要补查")
    }

    /// 补查同一座城市时已经画出来的区不先消失：补查回报一个就失败（断网），原来的七个照旧都在。
    func testRetryingTheSameCityKeepsTheDistrictsAlreadyDrawn() async {
        let viewModel = XinghuoViewModel()
        await viewModel.load(using: FixedSnapshotService(snapshot: .sampleFewPlaces(around: nanshan)), origin: nanshan)
        let provider = RetryFailsProvider(first: Array(Self.cityGrid.prefix(7)))
        provider.drawnCount = { viewModel.cityBoundaries.count }
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(viewModel.cityBoundaries.count, 7)
        await viewModel.loadBoundaries(using: provider)
        XCTAssertEqual(provider.cityCalls, 2)
        XCTAssertEqual(viewModel.cityBoundaries.count, 7, "补查失败把已经画出来的区清掉了")
        XCTAssertEqual(provider.smallestSeen, 7, "补查途中区数掉到了 \(provider.smallestSeen)")
        XCTAssertNotNil(viewModel.cityExtent)
    }

    /// 进页面和快照到达各叫一次：两轮不能交错，本市先查完再查全国。
    /// 旧代码第二次调用跳过本市、马上开查全国，两轮抢同一个高德查询口，本市要等全国 35 次查完。
    func testCityBoundariesFinishBeforeProvincesAndRunsDoNotInterleave() async {
        let viewModel = XinghuoViewModel()
        await viewModel.load(using: FixedSnapshotService(snapshot: .sampleFewPlaces(around: nanshan)), origin: nanshan)
        let provider = RecordingBoundaryProvider(districts: Self.cityGrid, complete: true)
        async let first: Void = viewModel.loadBoundaries(using: provider)
        async let second: Void = viewModel.loadBoundaries(using: provider)
        _ = await (first, second)
        XCTAssertEqual(provider.events, ["districts-start", "districts-end", "provinces-start", "provinces-end"])
        XCTAssertTrue(viewModel.cityBoundariesComplete)
        XCTAssertEqual(viewModel.cityExtent, cityBounds)
        // 一共几个区用区界的全集，不用接口的列表（它只有两个）。
        viewModel.select(scope: .city)
        XCTAssertEqual(viewModel.card(role: .blind)?.eyebrow, "深圳 · 9 个区里 2 个有陪跑员")
    }

    // MARK: - 问题 3：初始镜头

    /// 「中心」是标题和卡片之间那块的中心，不是整屏中心；图例那一行留在卡片上面。
    func testMapRectSitsBetweenTheHeaderAndTheCard() {
        let rect = XinghuoRegionLayout.mapRect(in: CGSize(width: 402, height: 874), headerBottom: 180, cardTop: 600)
        XCTAssertEqual(rect.minY, 180 + XinghuoRegionLayout.visibleTopGap)
        XCTAssertEqual(rect.maxY, 600 - XinghuoRegionLayout.legendSpace)
        XCTAssertEqual(rect.minX, XinghuoRegionLayout.horizontalInset)
    }

    /// 最大字号时标题区和卡片夹出来的带子太窄：退回设计稿的比例，不按几点高的带子取景（整张图会缩成一个点）。
    func testMapRectFallsBackWhenTheBandIsTooThin() {
        let size = CGSize(width: 402, height: 874)
        let rect = XinghuoRegionLayout.mapRect(in: size, headerBottom: 400, cardTop: 420)
        XCTAssertEqual(rect.minY, size.height * 0.23, accuracy: 0.001)
        XCTAssertEqual(rect.maxY, size.height * 0.61, accuracy: 0.001)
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
        await model.loadBoundaries(using: RecordingBoundaryProvider(districts: Self.cityGrid, complete: true))
        XCTAssertEqual(model.mineDistrictBounds, southWest)
    }

    func testCityCameraWithoutLocationFitsTheWholeCity() throws {
        let camera = try XCTUnwrap(XinghuoRegionLayout.cityCamera(cityBounds: cityBounds, district: nil, origin: nil, in: visible))
        let fit = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        XCTAssertEqual(camera.zoom, fit.zoomLevel)
        assertSamePlace(camera.center, fit.center)
    }

    /// 全国：整个中国在可见区域里居中放满，不以你为中心。
    func testNationCameraCentersChinaInTheVisibleArea() {
        let projection = XinghuoRegionLayout.nationCamera(in: visible).projection(in: visible)
        let bounds = XinghuoRegionLayout.nationBounds
        let northWest = projection.point(for: CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.minLng))
        let southEast = projection.point(for: CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.maxLng))
        XCTAssertEqual((northWest.x + southEast.x) / 2, visible.midX, accuracy: 0.01)
        XCTAssertEqual((northWest.y + southEast.y) / 2, visible.midY, accuracy: 0.01)
        XCTAssertTrue(visible.insetBy(dx: -0.5, dy: -0.5).contains(northWest))
        XCTAssertTrue(visible.insetBy(dx: -0.5, dy: -0.5).contains(southEast))
    }

    // MARK: - 问题 4：拖动和缩放

    private var cityLimits: XinghuoCamera.Limits {
        XinghuoCamera.Limits(bounds: cityBounds, zoom: 9...14)
    }

    /// 手指往右拖，看到的是西边（中心往西移），移动的距离等于拖的点数。
    func testDraggingRightMovesTheMapWithTheFinger() {
        let camera = XinghuoCamera(center: CLLocationCoordinate2D(latitude: 22.6, longitude: 114.1), zoom: 11)
        let before = camera.projection(in: visible)
        let moved = camera.panned(by: CGSize(width: 40, height: 0), limits: cityLimits)
        XCTAssertLessThan(moved.center.longitude, camera.center.longitude)
        // 拖之前在可见区域中心的那一点，拖之后跟着手指往右 40 点。
        let followed = moved.projection(in: visible).point(for: camera.center)
        XCTAssertEqual(followed.x - before.point(for: camera.center).x, 40, accuracy: 0.001)
    }

    /// 拖不出城市：中心停在城市范围的边上；缩放停在上下限。
    func testPanAndZoomStopAtTheLimits() {
        let camera = XinghuoCamera(center: CLLocationCoordinate2D(latitude: 22.6, longitude: 114.1), zoom: 11)
        let far = camera.panned(by: CGSize(width: -100_000, height: 100_000), limits: cityLimits)
        XCTAssertEqual(far.center.longitude, cityBounds.maxLng, accuracy: 1e-9)
        XCTAssertEqual(far.center.latitude, cityBounds.maxLat, accuracy: 1e-9, "往下拖看到的是北边")
        let anchor = CGPoint(x: visible.midX, y: visible.midY)
        XCTAssertEqual(camera.zoomed(by: 1000, about: anchor, anchor: anchor, limits: cityLimits).zoom, 14)
        XCTAssertEqual(camera.zoomed(by: 0.001, about: anchor, anchor: anchor, limits: cityLimits).zoom, 9)
    }

    /// 双指缩放：两指中间那一点下面的地方不动。
    func testPinchKeepsThePlaceUnderTheFingers() {
        let camera = XinghuoCamera(center: CLLocationCoordinate2D(latitude: 22.6, longitude: 114.1), zoom: 11)
        let pivot = CGPoint(x: visible.midX + 60, y: visible.midY - 30)
        let anchor = CGPoint(x: visible.midX, y: visible.midY)
        let before = camera.projection(in: visible)
        let under = XinghuoMercatorProjection.coordinate(world: CGPoint(
            x: XinghuoMercatorProjection.world(camera.center).x + (pivot.x - anchor.x) / before.worldPoints,
            y: XinghuoMercatorProjection.world(camera.center).y + (pivot.y - anchor.y) / before.worldPoints))
        let zoomed = camera.zoomed(by: 2, about: pivot, anchor: anchor, limits: cityLimits)
        XCTAssertEqual(zoomed.zoom, 12, accuracy: 1e-9)
        let after = zoomed.projection(in: visible).point(for: under)
        XCTAssertEqual(after.x, pivot.x, accuracy: 0.001)
        XCTAssertEqual(after.y, pivot.y, accuracy: 0.001)
    }

    /// 全国的拖动范围包住高德省界实际到的地方（省界里有更南的岛时也拖得到）。
    func testNationLimitsCoverEverythingTheProvincesReach() {
        let south = XinghuoBoundary(adcode: "460000", name: "海南省", centerLat: 19, centerLng: 110,
                                    rings: [[111, 9, 112, 9, 112, 10, 111, 10]])
        let initial = XinghuoRegionLayout.nationCamera(in: visible)
        let limits = XinghuoRegionLayout.nationLimits(provinces: [south], initial: initial)
        XCTAssertEqual(limits.bounds.minLat, 9)
        XCTAssertEqual(limits.bounds.maxLat, XinghuoRegionLayout.nationBounds.maxLat)
        XCTAssertTrue(limits.zoom.contains(initial.zoom))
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

    /// 飞回原位：起点是拖到的镜头，终点正好是初始镜头。
    func testFlightStartsWhereYouLeftItAndEndsAtTheInitialCamera() {
        let from = XinghuoCamera(center: CLLocationCoordinate2D(latitude: 22.7, longitude: 114.4), zoom: 12.3)
        let to = XinghuoCamera(center: CLLocationCoordinate2D(latitude: 22.52, longitude: 113.85), zoom: 10.4)
        XCTAssertEqual(from.interpolated(to: to, progress: 0).zoom, from.zoom)
        let end = from.interpolated(to: to, progress: 1)
        XCTAssertEqual(end.zoom, to.zoom, accuracy: 1e-9)
        XCTAssertEqual(end.center.latitude, to.center.latitude, accuracy: 1e-9)
        XCTAssertEqual(end.center.longitude, to.center.longitude, accuracy: 1e-9)
    }
}

/// 第一次给 `first`（没查齐）；第二次（补查）回报一个区后整轮失败。记下补查途中地图上最少剩几个区。
@MainActor
private final class RetryFailsProvider: XinghuoBoundaryProviding {
    private(set) var cityCalls = 0
    private(set) var smallestSeen = Int.max
    /// 页面上此刻有几个区（回报进度之后读）。
    var drawnCount: (() -> Int)?
    private let first: [XinghuoBoundary]

    init(first: [XinghuoBoundary]) {
        self.first = first
    }

    func districts(ofCity cityAdcode: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        cityCalls += 1
        if cityCalls == 1 { return XinghuoBoundarySet(boundaries: first, isComplete: false) }
        onProgress([first[0]])
        smallestSeen = min(smallestSeen, drawnCount?() ?? .max)
        throw XinghuoBoundaryError.failed("断网")
    }

    func provinces(onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        XinghuoBoundarySet(boundaries: [], isComplete: true)
    }
}

private struct FixedSnapshotService: XinghuoServing {
    let snapshot: XinghuoSnapshot

    func snapshot(latitude: Double?, longitude: Double?) async throws -> XinghuoSnapshot {
        snapshot
    }
}

/// 记下调用先后。查区界时让出一下（像真的在等高德），好看出第二轮有没有插进来。
@MainActor
private final class RecordingBoundaryProvider: XinghuoBoundaryProviding {
    private(set) var events: [String] = []
    private let districts: [XinghuoBoundary]
    private let complete: Bool

    init(districts: [XinghuoBoundary], complete: Bool) {
        self.districts = districts
        self.complete = complete
    }

    func districts(ofCity cityAdcode: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        events.append("districts-start")
        try await Task.sleep(nanoseconds: 50_000_000)
        onProgress(districts)
        events.append("districts-end")
        return XinghuoBoundarySet(boundaries: districts, isComplete: complete)
    }

    func provinces(onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        events.append("provinces-start")
        try await Task.sleep(nanoseconds: 10_000_000)
        events.append("provinces-end")
        return XinghuoBoundarySet(boundaries: [], isComplete: true)
    }
}
