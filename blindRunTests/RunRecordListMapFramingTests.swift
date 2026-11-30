import CoreLocation
import XCTest
@testable import blindRun

/// 跑步记录列表 88pt 小图与跑者完成页路线小图的取景（#1004）。
///
/// 2026-11-22 真机：一圈约 1.3 公里见方的环湖路线，列表小图停在默认 15 级，只露出右下角一段。
/// 算错时界面不报错，UI 测试构建又默认关地图，所以只能在这里钉住。
/// 判据用标准墨卡托投影（256 × 2^z 点绕地球一圈）把每个点投到屏幕上，不用被测实现里那套「米每点」近似。
final class RunRecordListMapFramingTests: XCTestCase {
    private let origin = CLLocationCoordinate2D(latitude: 22.5120, longitude: 113.9480)
    private let loopMetres = 1_300.0

    /// 环湖一圈：西南角出发，每边中点多一个点，绕回起点。
    private var lakeLoop: [CLLocationCoordinate2D] {
        let dLat = loopMetres / 111_320
        let dLng = loopMetres / (111_320 * cos(origin.latitude * .pi / 180))
        let fractions: [(north: Double, east: Double)] = [
            (0, 0), (0.5, 0), (1, 0), (1, 0.5), (1, 1), (0.5, 1), (0, 1), (0, 0.5), (0, 0)
        ]
        return fractions.map {
            CLLocationCoordinate2D(latitude: origin.latitude + $0.north * dLat, longitude: origin.longitude + $0.east * dLng)
        }
    }

    /// 点相对地图中心的屏幕偏移（点）。
    private func screenOffset(_ point: CLLocationCoordinate2D, center: CLLocationCoordinate2D, zoom: CGFloat) -> CGPoint {
        let world = 256 * pow(2, Double(zoom))
        func x(_ longitude: Double) -> Double { (longitude + 180) / 360 * world }
        func y(_ latitude: Double) -> Double {
            let phi = latitude * .pi / 180
            return (1 - log(tan(phi) + 1 / cos(phi)) / .pi) / 2 * world
        }
        return CGPoint(x: x(point.longitude) - x(center.longitude), y: y(point.latitude) - y(center.latitude))
    }

    /// 整条路线都在地图扣掉四边 `padding` 的框里。半个点的余量给浮点误差。
    private func fitsInside(
        _ coordinates: [CLLocationCoordinate2D], size: CGSize, padding: CGFloat,
        center: CLLocationCoordinate2D, zoom: CGFloat
    ) -> Bool {
        let halfWidth = size.width / 2 - padding + 0.5
        let halfHeight = size.height / 2 - padding + 0.5
        return coordinates.allSatisfy {
            let offset = screenOffset($0, center: center, zoom: zoom)
            return abs(offset.x) <= halfWidth && abs(offset.y) <= halfHeight
        }
    }

    /// 整圈落在 88pt 扣掉四边 16pt 的框里；同一个中心换成默认 15 级就装不下 —— 这正是 #1004 的现象。
    /// 再放大半级也装不下：级别不是随便取了个很小的值蒙混过关。
    @MainActor
    func testWholeLakeLoopFitsInsideThePaddedListMap() {
        let map = RunRecordListMap.map(lakeLoop)
        let size = CGSize(width: RunRecordListMap.side, height: RunRecordListMap.side)
        let padding = RunRecordListMap.routePadding

        XCTAssertTrue(
            fitsInside(lakeLoop, size: size, padding: padding, center: map.centerCoordinate, zoom: map.zoomLevel),
            "\(map.zoomLevel) 级下路线出框"
        )
        XCTAssertFalse(
            fitsInside(lakeLoop, size: size, padding: padding, center: map.centerCoordinate, zoom: 15),
            "默认 15 级也装得下，这条用例区分不了「按路线范围算」和「没算」"
        )
        XCTAssertLessThan(map.zoomLevel, 13, "1.3 公里见方装进 56pt，级别应在 12.6 左右")
        XCTAssertFalse(
            fitsInside(lakeLoop, size: size, padding: padding, center: map.centerCoordinate, zoom: map.zoomLevel + 0.5),
            "级别算得太保守：再放大半级也装得下"
        )
    }

    /// 中心是路线外框的中心（不是起点）；两条折线都不标 `isPrimary`，不走 `AMapContainer` 的自动取景。
    @MainActor
    func testListMapCentresOnTheRouteAndSkipsTheAutomaticFit() {
        let map = RunRecordListMap.map(lakeLoop)

        XCTAssertEqual(map.centerCoordinate.latitude, origin.latitude + loopMetres / 111_320 / 2, accuracy: 1e-9)
        XCTAssertFalse(map.polylines.contains(where: \.isPrimary), "标了 isPrimary 会走 setVisibleMapRect，小图上不生效")
        XCTAssertTrue(map.isDecorative)
        XCTAssertTrue(map.mutedBasemap)
    }

    /// 跑者完成页 84pt 高的扁图同一套算法，按地图实际宽高算：扁图里是高度卡住。
    @MainActor
    func testRunCardsRouteMapFitsTheWholeLoopInItsActualSize() {
        let size = CGSize(width: 345, height: BlindRunCardsMetrics.routeHeight)
        let padding = BlindRunCardsRouteMap.routePadding
        let map = BlindRunCardsRouteMap.map(lakeLoop, size: size)

        XCTAssertTrue(fitsInside(lakeLoop, size: size, padding: padding, center: map.centerCoordinate, zoom: map.zoomLevel))
        XCTAssertFalse(fitsInside(lakeLoop, size: size, padding: padding, center: map.centerCoordinate, zoom: 15))
        XCTAssertFalse(map.polylines.contains(where: \.isPrimary))
    }
}
