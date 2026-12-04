import XCTest
@testable import blindRun

/// `LiveEscortSessionCoordinator.releaseOwnedOrder`：页面手上的单离开活跃态时的唯一入口（OpenSpec `release-owned-order`）。
/// 跑完换「跑完了」绿卡并保留里程，其余直接收会话（#1081）。
@available(iOS 16.2, *)
@MainActor
final class LiveEscortReleaseOwnedOrderTests: XCTestCase {

    private static let orderId: Int64 = 10_820
    private static let stats = TrackStats(distanceMeters: 3_100, durationSeconds: 1_200, avgPaceSecPerKm: 387)

    func testCompletedFinishesTheCardWithMileageThenClearsTheSession() {
        let (realtime, coordinator) = makeRunningSession()
        let controller = RunLiveActivityController.shared
        controller.resetEventsForTesting()

        coordinator.releaseOwnedOrder(Self.orderId, status: .completed)

        XCTAssertEqual(controller.eventsForTesting.first, "finish-requested:\(Self.orderId):stats", "\(controller.eventsForTesting)")
        XCTAssertNil(coordinator.activeOrderID)
        XCTAssertFalse(realtime.registeredActiveOrderIDsForTesting.contains(Self.orderId))
    }

    func testOtherExitsClearTheSessionWithoutFinishing() {
        for status in [RunOrderStatus.cancelled, .rematching, nil] {
            let (realtime, coordinator) = makeRunningSession()
            let controller = RunLiveActivityController.shared
            controller.resetEventsForTesting()

            coordinator.releaseOwnedOrder(Self.orderId, status: status)

            XCTAssertFalse(controller.eventsForTesting.contains { $0.hasPrefix("finish-requested") }, "\(String(describing: status))：\(controller.eventsForTesting)")
            XCTAssertEqual(controller.eventsForTesting.first, "end", "\(String(describing: status))")
            XCTAssertNil(coordinator.activeOrderID, "\(String(describing: status))")
            XCTAssertFalse(realtime.registeredActiveOrderIDsForTesting.contains(Self.orderId), "\(String(describing: status))")
        }
    }

    /// 页面手上的单号与协调器在跟的不是同一单时，照样注销页面那一单（原来成对调用的行为）。
    func testUnregistersThePagesOrderEvenWhenTheSessionFollowsAnother() {
        let (realtime, coordinator) = makeRunningSession()
        realtime.registerActiveOrder(Self.orderId + 1, status: .pendingMatch)

        coordinator.releaseOwnedOrder(Self.orderId + 1, status: .cancelled)

        XCTAssertFalse(realtime.registeredActiveOrderIDsForTesting.contains(Self.orderId + 1))
        XCTAssertNil(coordinator.activeOrderID)
    }

    private func makeRunningSession() -> (AppRealtimeCoordinator, LiveEscortSessionCoordinator) {
        let realtime = AppRealtimeCoordinator()
        let coordinator = LiveEscortSessionCoordinator(realtimeCoordinator: realtime)
        coordinator.updateOwnedOrder(orderID: Self.orderId, status: .inProgress)
        coordinator.submitTrackStats(Self.stats, orderID: Self.orderId)
        XCTAssertTrue(realtime.registeredActiveOrderIDsForTesting.contains(Self.orderId), "前提：这一单登记过")
        return (realtime, coordinator)
    }
}
