import CoreLocation
import XCTest
@testable import blindRun

/// 跑步四屏地图：对方的点怎么走、自己的蓝点指哪（#1111）。
@MainActor
final class MapLiveMotionTests: XCTestCase {
    private let origin = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)

    /// 往北挪 `meters` 米。
    private func north(_ meters: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: origin.latitude + meters / 111_320, longitude: origin.longitude)
    }

    // MARK: - 对方的点

    func testRegularFiveSecondStepSlidesForSlightlyLessThanTheReportInterval() {
        let motion = PeerMarkerMotion.decide(from: origin, to: north(20), sinceLastPoint: 5, reduceMotion: false)
        XCTAssertEqual(motion, .animate(duration: CGFloat(LiveEscortSessionCoordinator.reportInterval * 0.9)))
    }

    /// 门槛两边各取一个：把门槛改大或删掉，第二条就会变成滑过去。
    func testLongGapOrLongJumpTeleportsInsteadOfDrawingAnInventedPath() {
        XCTAssertNotEqual(PeerMarkerMotion.decide(from: origin, to: north(20), sinceLastPoint: 15, reduceMotion: false), .jump)
        XCTAssertEqual(PeerMarkerMotion.decide(from: origin, to: north(20), sinceLastPoint: 16, reduceMotion: false), .jump)
        XCTAssertNotEqual(PeerMarkerMotion.decide(from: origin, to: north(290), sinceLastPoint: 5, reduceMotion: false), .jump)
        XCTAssertEqual(PeerMarkerMotion.decide(from: origin, to: north(320), sinceLastPoint: 5, reduceMotion: false), .jump)
    }

    func testReduceMotionAlwaysJumps() {
        XCTAssertEqual(PeerMarkerMotion.decide(from: origin, to: north(20), sinceLastPoint: 5, reduceMotion: true), .jump)
    }

    func testPeerAnnotationKeepsItsTargetSoRepeatedRendersDoNotRestartTheAnimation() {
        let item = MapAnnotationItem(id: "p", coordinate: origin, title: "陪跑员", subtitle: nil, kind: .peer)
        let annotation = AMapContainer.StyledMapPointAnnotation(item: item)
        let moved = MapAnnotationItem(id: "p", coordinate: north(20), title: "陪跑员", subtitle: nil, kind: .peer)
        XCTAssertTrue(annotation.update(with: moved, animatesPeer: true))
        XCTAssertFalse(annotation.update(with: moved, animatesPeer: true), "同一个目标点再来一次不算变化（动画途中 coordinate 是中间点）")
    }

    // MARK: - 自己的蓝点

    private func location(speed: Double, course: Double, courseAccuracy: Double) -> CLLocation {
        CLLocation(
            coordinate: origin, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
            course: course, courseAccuracy: courseAccuracy, speed: speed, speedAccuracy: 0.5, timestamp: Date()
        )
    }

    func testRunningUsesGPSCourse() {
        XCTAssertEqual(UserHeadingSource.direction(location: location(speed: 2.8, course: 90, courseAccuracy: 10), compass: 200), 90)
    }

    /// 速度门槛两边：1.4 米/秒（快走）用罗盘，1.5 用移动方向。
    func testStandingOrWalkingUsesCompass() {
        XCTAssertEqual(UserHeadingSource.direction(location: location(speed: 1.4, course: 90, courseAccuracy: 10), compass: 200), 200)
        XCTAssertEqual(UserHeadingSource.direction(location: location(speed: 1.5, course: 90, courseAccuracy: 10), compass: 200), 90)
    }

    func testInaccurateOrMissingCourseFallsBackToCompass() {
        XCTAssertEqual(UserHeadingSource.direction(location: location(speed: 3, course: 90, courseAccuracy: 45), compass: 200), 200)
        XCTAssertEqual(UserHeadingSource.direction(location: location(speed: 3, course: -1, courseAccuracy: -1), compass: 200), 200)
        XCTAssertEqual(
            UserHeadingSource.direction(location: location(speed: 3, course: 90, courseAccuracy: -1), compass: 200), 90,
            "高德新建的 CLLocation 可能不带误差：方向有效就用，不因误差未知退回罗盘"
        )
        XCTAssertNil(UserHeadingSource.direction(location: nil, compass: nil))
    }
}
