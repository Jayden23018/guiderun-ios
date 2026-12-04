import XCTest
@testable import blindRun

/// 跑完前后消息先后乱序时，陪跑会话和锁屏卡怎么收（#1081 的同类）。
/// 三条：首页刷新发现单子消失、终态后迟到的旧回包、另一单跑完的消息迟到。
@available(iOS 16.2, *)
@MainActor
final class LiveEscortLateUpdateTests: XCTestCase {

    private static let orderId: Int64 = 10_840
    private static let stats = TrackStats(distanceMeters: 4_200, durationSeconds: 1_500, avgPaceSecPerKm: 357)

    // MARK: 首页刷新发现单子消失

    func testVanishedRunningOrderThatTurnsOutCompletedFinishesTheCardWithMileage() async throws {
        let (_, coordinator) = makeRunningSession()
        let orders = FakeOrderService()
        orders.orderDetailResult = .success(.preview(orderId: Self.orderId, status: .completed))
        let controller = RunLiveActivityController.shared
        controller.resetEventsForTesting()

        coordinator.releaseVanishedOrder(Self.orderId, orders: orders)
        try await waitUntil { coordinator.activeOrderID == nil }

        let events = controller.eventsForTesting
        XCTAssertTrue(events.contains("finish-requested:\(Self.orderId):stats"), "\(events)")
        XCTAssertFalse(events.prefix { !$0.hasPrefix("finish-requested") }.contains("end"), "换绿卡之前跑步卡被收掉了：\(events)")
        XCTAssertEqual(orders.callCount("orderDetail(orderId:)"), 1)
    }

    func testVanishedRunningOrderWithoutAnAnswerClearsTheSessionAsBefore() async throws {
        let (_, coordinator) = makeRunningSession()
        let orders = FakeOrderService() // orderDetail 没打桩 ⇒ 抛错，等于取不到详情
        let controller = RunLiveActivityController.shared
        controller.resetEventsForTesting()

        coordinator.releaseVanishedOrder(Self.orderId, orders: orders)
        try await waitUntil { coordinator.activeOrderID == nil }

        XCTAssertFalse(controller.eventsForTesting.contains { $0.hasPrefix("finish-requested") }, "\(controller.eventsForTesting)")
        XCTAssertTrue(controller.eventsForTesting.contains("end"), "\(controller.eventsForTesting)")
    }

    /// 没在跑（还没出发）的单消失：不问详情，立即收会话，与原来的 `clearOwnedOrder()` 一样。
    func testVanishedOrderThatIsNotRunningClearsImmediatelyWithoutAsking() {
        let realtime = AppRealtimeCoordinator()
        let coordinator = LiveEscortSessionCoordinator(realtimeCoordinator: realtime)
        coordinator.updateOwnedOrder(orderID: Self.orderId, status: .driverEnRoute)
        let orders = FakeOrderService()

        coordinator.releaseVanishedOrder(Self.orderId, orders: orders)

        XCTAssertNil(coordinator.activeOrderID)
        XCTAssertEqual(orders.callCount("orderDetail(orderId:)"), 0)
    }

    /// 等详情期间推送已经把这一单收掉、又接上了下一单：详情回来后什么也不做，不许拆掉下一单。
    /// 详情打桩成 `CANCELLED`：打成 `COMPLETED` 时「跟着另一单不拆」那条分支也会保住下一单，删掉守卫也照样绿。
    func testVanishedOrderAnswerArrivingAfterTheSessionMovedOnIsIgnored() async throws {
        let (_, coordinator) = makeRunningSession()
        let orders = FakeOrderService()
        orders.orderDetailResult = .success(.preview(orderId: Self.orderId, status: .cancelled))

        coordinator.releaseVanishedOrder(Self.orderId, orders: orders)
        coordinator.updateOwnedOrder(orderID: Self.orderId + 1, status: .driverEnRoute)
        try await waitUntil { orders.callCount("orderDetail(orderId:)") == 1 }
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(coordinator.activeOrderID, Self.orderId + 1)
    }

    // MARK: 终态后迟到的旧回包

    func testStaleInProgressAfterCompletionDoesNotReopenTheSession() {
        let (realtime, coordinator) = makeRunningSession()
        coordinator.updateOwnedOrder(orderID: Self.orderId, status: .completed)
        XCTAssertNil(coordinator.activeOrderID, "前提：跑完已收会话")

        coordinator.updateOwnedOrder(orderID: Self.orderId, status: .inProgress)

        XCTAssertNil(coordinator.activeOrderID)
        XCTAssertFalse(realtime.registeredActiveOrderIDsForTesting.contains(Self.orderId))
    }

    /// 取消从页面收尾入口走（不经 `updateOwnedOrder`），同样要记下终态。
    func testStaleInProgressAfterCancellationThroughReleaseDoesNotReopen() {
        let (_, coordinator) = makeRunningSession()
        coordinator.releaseOwnedOrder(Self.orderId, status: .cancelled)

        coordinator.updateOwnedOrder(orderID: Self.orderId, status: .inProgress)

        XCTAssertNil(coordinator.activeOrderID)
    }

    // MARK: 另一单跑完的消息迟到

    func testCompletionOfAnotherOrderKeepsTheRunningSession() {
        let (realtime, coordinator) = makeRunningSession()
        realtime.registerActiveOrder(Self.orderId + 1, status: .inProgress)
        let controller = RunLiveActivityController.shared
        controller.resetEventsForTesting()

        coordinator.releaseOwnedOrder(Self.orderId + 1, status: .completed)

        XCTAssertEqual(coordinator.activeOrderID, Self.orderId)
        XCTAssertFalse(controller.eventsForTesting.contains("end"), "\(controller.eventsForTesting)")
        XCTAssertFalse(realtime.registeredActiveOrderIDsForTesting.contains(Self.orderId + 1))
    }

    // MARK: -

    private func makeRunningSession() -> (AppRealtimeCoordinator, LiveEscortSessionCoordinator) {
        let realtime = AppRealtimeCoordinator()
        let coordinator = LiveEscortSessionCoordinator(realtimeCoordinator: realtime)
        // 要配身份和角色：没配时排队的 `evaluateSession` 一跑就 `clearRuntimeSession()`，结束跑步卡、清空里程，
        // 异步用例等详情的那一下会让它先跑，断言就测不到真东西（生产里两者都有值）。
        coordinator.configure(identityKey: "late-update-tests", role: .volunteer, webSocketService: nil)
        coordinator.updateOwnedOrder(orderID: Self.orderId, status: .inProgress)
        coordinator.submitTrackStats(Self.stats, orderID: Self.orderId)
        return (realtime, coordinator)
    }

    /// 等协调器里的 `Task` 跑完。用 `Task.sleep` 让出主线程，不空转 RunLoop（记忆 `async-test-runloop-spin-starves-main-actor`）。
    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 3) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return XCTFail("等了 \(timeout) 秒条件仍不成立") }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
