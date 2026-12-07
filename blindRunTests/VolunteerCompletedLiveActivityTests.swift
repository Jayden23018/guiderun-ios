import XCTest
@testable import blindRun

/// 陪跑员跑完一单时锁屏换「跑完了」绿卡，手上要有里程（#1081）。
///
/// 同一条 `COMPLETED` 推送，陪跑员首页和订单页各收一次。首页那条订阅是 `receive(on: .main)`，
/// 订单页那条走 `OrderLiveTrack` 的 `AsyncStream`，两者都排到主队列上，首页那条先到。
/// 修之前首页把 `COMPLETED` 当丢单：`clearOwnedOrder()` 先收掉跑步卡、清空里程，
/// 订单页随后的 `updateOwnedOrder(.completed)` 拿到的里程是空的。
///
/// 单测里不起真卡，`finish` 的真实效果看不到；用例看 `finish-requested` 那条调试记录：
/// 第一次换绿卡时手上有没有里程，以及它之前有没有先 `end` 过。
@available(iOS 16.2, *)
@MainActor
final class VolunteerCompletedLiveActivityTests: XCTestCase {

    private static let orderId: Int64 = 10_810
    private static let stats = TrackStats(distanceMeters: 5_204, durationSeconds: 2_021, avgPaceSecPerKm: 388)

    /// view model 对 `AppState` 是 `weak` 引用：测试必须自己持有它。
    private var retained: [AppState] = []

    func testCompletedPushFinishesTheCardWithMileageWhenHomeAndOrderPageAreBothOpen() async throws {
        let appState = makeAppState()
        let speech = SpeechService()
        let order = OrderDetailResponse.preview(orderId: Self.orderId, status: .inProgress)
        let home = VolunteerHomeViewModel()
        home.configure(with: appState, speechService: speech)
        home.activeOrder = order
        let page = VolunteerInServiceViewModel()
        page.configure(with: appState, speechService: speech, initialOrder: order)
        page.startPolling(orderId: Self.orderId)
        appState.realtimeCoordinator.registerActiveOrder(Self.orderId, status: .inProgress)
        // 订单页拉到 `/track` 会 `submitTrackStats` 推给锁屏卡（单测里没有真卡，`sync` 会记一条 `end`）。
        // 先等它第一次轮询（订单 + `/track`，Mock 各 300ms）落地，再清记录；之后 10 秒内它不会再拉。
        try await Task.sleep(nanoseconds: 900_000_000)

        try await assertFinishKeepsMileage(appState: appState)
        XCTAssertNil(home.activeOrder, "首页的当前订单没清掉")
        page.stopPolling()
    }

    /// 订单页没开（只剩首页）时同样要换绿卡。修之前这条路径根本不调 `finish`。
    func testCompletedPushFinishesTheCardWithMileageFromTheHomeAlone() async throws {
        let appState = makeAppState()
        let order = OrderDetailResponse.preview(orderId: Self.orderId, status: .inProgress)
        let home = VolunteerHomeViewModel()
        home.configure(with: appState, speechService: SpeechService())
        home.activeOrder = order
        appState.liveEscortCoordinator.updateOwnedOrder(orderID: Self.orderId, status: .inProgress)
        appState.realtimeCoordinator.registerActiveOrder(Self.orderId, status: .inProgress)

        try await assertFinishKeepsMileage(appState: appState)
        XCTAssertNil(home.activeOrder)
        XCTAssertNil(appState.liveEscortCoordinator.activeOrderID, "跑完后会话没收")
    }

    /// 其余离开跑步的状态仍走丢单那条路：不换绿卡。
    func testCancelledPushDoesNotFinishTheCard() async throws {
        let appState = makeAppState()
        let order = OrderDetailResponse.preview(orderId: Self.orderId, status: .inProgress)
        let home = VolunteerHomeViewModel()
        home.configure(with: appState, speechService: SpeechService())
        home.activeOrder = order
        appState.liveEscortCoordinator.updateOwnedOrder(orderID: Self.orderId, status: .inProgress)
        appState.realtimeCoordinator.registerActiveOrder(Self.orderId, status: .inProgress)
        let controller = RunLiveActivityController.shared
        controller.resetEventsForTesting()

        pushStatus(appState.realtimeCoordinator, to: .cancelled)
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertFalse(controller.eventsForTesting.contains { $0.hasPrefix("finish-requested") }, "\(controller.eventsForTesting)")
        XCTAssertNil(home.activeOrder)
        XCTAssertNil(appState.liveEscortCoordinator.activeOrderID)
    }

    // MARK: - Helpers

    private func assertFinishKeepsMileage(appState: AppState, file: StaticString = #filePath, line: UInt = #line) async throws {
        let coordinator = appState.liveEscortCoordinator
        XCTAssertEqual(coordinator.activeOrderID, Self.orderId, "前提：会话在跟这一单", file: file, line: line)
        coordinator.submitTrackStats(Self.stats, orderID: Self.orderId)
        let controller = RunLiveActivityController.shared
        controller.resetEventsForTesting()

        pushStatus(appState.realtimeCoordinator, to: .completed)
        try await Task.sleep(nanoseconds: 300_000_000)

        let events = controller.eventsForTesting
        let firstFinish = try XCTUnwrap(
            events.firstIndex { $0.hasPrefix("finish-requested:\(Self.orderId)") },
            "跑完没有换绿卡：\(events)", file: file, line: line
        )
        XCTAssertEqual(events[firstFinish], "finish-requested:\(Self.orderId):stats", "换绿卡时里程已被清空：\(events)", file: file, line: line)
        XCTAssertFalse(events[..<firstFinish].contains("end"), "换绿卡之前跑步卡已被收掉：\(events)", file: file, line: line)
    }

    private func makeAppState() -> AppState {
        let service = FakeOrderService()
        service.orderDetailResult = .success(.preview(orderId: Self.orderId, status: .inProgress))
        let appState = AppState(orders: service)
        appState.currentEnvironment = .mock
        retained.append(appState)
        return appState
    }

    private func pushStatus(_ coordinator: AppRealtimeCoordinator, to: RunOrderStatus) {
        coordinator.simulateIncomingEventForTesting(
            .orderStatusChanged(WSOrderStatusChanged(
                type: WSMessageType.orderStatusChanged.rawValue,
                orderId: Self.orderId,
                fromStatus: RunOrderStatus.inProgress.rawValue,
                toStatus: to.rawValue,
                message: "陪跑结束",
                ttsText: "陪跑结束",
                priority: "NORMAL",
                timestamp: "2026-12-04T10:00:00"
            ))
        )
    }
}
