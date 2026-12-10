import XCTest
@testable import blindRun

/// 出发屏「陪跑员约 X 分钟到 · 离集合点约 X 米」的文案与自动播报节奏（#1111，负责人 2026-12-10 定「越近越密」）。
@MainActor
final class VolunteerApproachAnnouncerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let order: Int64 = 42

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    // MARK: - 文案

    func testScreenLineJoinsMinutesAndDistanceAndNeverInventsEither() {
        XCTAssertEqual(VolunteerApproachCopy.screenLine(minutes: 8, meters: 604), "陪跑员约 8 分钟到 · 离集合点约 600 米")
        XCTAssertEqual(VolunteerApproachCopy.screenLine(minutes: nil, meters: 1_234), "陪跑员离集合点约 1.2 公里")
        XCTAssertEqual(VolunteerApproachCopy.screenLine(minutes: 3, meters: nil), "陪跑员约 3 分钟到")
        XCTAssertEqual(VolunteerApproachCopy.screenLine(minutes: 0, meters: nil), "陪跑员马上到")
        XCTAssertNil(VolunteerApproachCopy.screenLine(minutes: nil, meters: nil))
    }

    func testStatusSentenceCarriesBackendMinutesOnlyWhenPresent() {
        var detail = Self.makeOrder(status: .driverEnRoute)
        XCTAssertEqual(detail.blindRunnerAnnouncement(), "陪跑员已出发，正在前往出发地点。")
        detail.eta = EtaView(remainingMinutes: 8)
        XCTAssertEqual(detail.blindRunnerAnnouncement(), "陪跑员已出发，正在前往出发地点，约 8 分钟到。")
    }

    // MARK: - 播报节奏

    func testEnteringEnRouteOnlySetsBaselineBecauseTheStatusSentenceAlreadySaidIt() {
        var announcer = VolunteerApproachAnnouncer()
        XCTAssertNil(announcer.next(orderID: order, status: .driverEnRoute, minutes: 10, meters: 2_000, now: at(0)))
        XCTAssertNil(announcer.next(orderID: order, status: .driverEnRoute, minutes: 10, meters: 1_900, now: at(200)), "分钟数没变不念")
    }

    func testFirstMinutesAfterAnEmptyBaselineAreSpokenAtOnce() {
        var announcer = VolunteerApproachAnnouncer()
        XCTAssertNil(announcer.next(orderID: order, status: .driverEnRoute, minutes: nil, meters: nil, now: at(0)))
        XCTAssertEqual(
            announcer.next(orderID: order, status: .driverEnRoute, minutes: 9, meters: 1_500, now: at(10)),
            "陪跑员约 9 分钟到，离集合点约 1.5 公里。"
        )
    }

    /// 间隔取 119 秒和 120 秒两边：把间隔改小或改成「每变就念」，第一条就会念出来。
    func testFarAwayChangesWaitForTheTwoMinuteInterval() {
        var announcer = VolunteerApproachAnnouncer()
        _ = announcer.next(orderID: order, status: .driverEnRoute, minutes: 10, meters: 2_000, now: at(0))
        XCTAssertNil(announcer.next(orderID: order, status: .driverEnRoute, minutes: 9, meters: 1_800, now: at(119)))
        XCTAssertEqual(
            announcer.next(orderID: order, status: .driverEnRoute, minutes: 9, meters: 1_800, now: at(120)),
            "陪跑员约 9 分钟到，离集合点约 1.8 公里。",
            "被间隔压住的变化，过了间隔下一次调用补念"
        )
        XCTAssertNil(announcer.next(orderID: order, status: .driverEnRoute, minutes: 9, meters: 1_700, now: at(300)), "念过的分钟数不再念")
    }

    func testWithinTwoMinutesEveryChangeIsSpokenAndAlmostThereOnlyOnce() {
        var announcer = VolunteerApproachAnnouncer()
        _ = announcer.next(orderID: order, status: .driverEnRoute, minutes: 4, meters: 900, now: at(0))
        XCTAssertEqual(
            announcer.next(orderID: order, status: .driverEnRoute, minutes: 2, meters: 400, now: at(30)),
            "陪跑员快到了，约 2 分钟到，离集合点约 400 米。"
        )
        XCTAssertEqual(
            announcer.next(orderID: order, status: .driverEnRoute, minutes: 1, meters: 200, now: at(60)),
            "陪跑员约 1 分钟到，离集合点约 200 米。"
        )
    }

    func testLeavingEnRouteResetsSoTheNextDepartureStartsFresh() {
        var announcer = VolunteerApproachAnnouncer()
        _ = announcer.next(orderID: order, status: .driverEnRoute, minutes: 2, meters: 300, now: at(0))
        XCTAssertNil(announcer.next(orderID: order, status: .driverArrived, minutes: nil, meters: 20, now: at(60)))
        XCTAssertNil(announcer.next(orderID: order, status: .driverEnRoute, minutes: 5, meters: 900, now: at(70)), "重新进出发态先记基线")
        XCTAssertEqual(
            announcer.next(orderID: order, status: .driverEnRoute, minutes: 2, meters: 300, now: at(80)),
            "陪跑员快到了，约 2 分钟到，离集合点约 300 米。"
        )
    }

    private static func makeOrder(status: RunOrderStatus) -> OrderDetailResponse {
        OrderDetailResponse(
            orderId: 42, status: status, startAddress: "测试出发点", startLatitude: nil, startLongitude: nil,
            endAddress: nil, endLatitude: nil, endLongitude: nil, plannedStart: nil, plannedEnd: nil,
            blindName: nil, blindPhone: nil, volunteerPhone: nil, acceptedAt: nil, createdAt: nil,
            expectedDurationMinutes: nil, pacePreference: nil, routePreference: nil, routeNotes: nil,
            hasGuideDogThisRun: nil, specialNotes: nil, visionLevel: nil, tetherPreference: nil, chatPreference: nil
        )
    }
}
