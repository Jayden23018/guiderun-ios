import Combine
import XCTest
@testable import blindRun

/// backend#1116：`ORDER_STATUS_CHANGED` 改到事务提交后才发，同一事务里配对的模板通知（`APP_NOTIFICATION`）现在
/// **先到**，状态帧**后到**。此前 `end-waiting`、盲人取消是状态帧在前，派单 / 重新匹配 / 客服结单是模板通知在前。
///
/// 每条路径两种到达顺序各跑一遍，断言同一个结果：
/// - 订单页只收到一次状态变化（页面自己念状态那一句）；
/// - 横幅：「跟状态变化说同一件事」的那 8 种生命周期通知（`lifecycleStatus`）被压掉，不多念；
///   不在那张表里的通知（客服结单、等待结束、通话关闭、盲人临近开跑取消）照常出一条，不多不少，不被误压。
@MainActor
final class OrderStatusFrameOrderingTests: XCTestCase {
    private let holdDelay: TimeInterval = 0.05
    private let orderID: Int64 = 77

    private enum Arrival: CaseIterable { case templateFirst, statusFirst }

    private struct Outcome {
        var banners: [String]
        var updates: [RunOrderStatus]
        var heldCount: Int
        var refreshRequested: Bool
    }

    /// 跑一条路径：登记订单 → 按给定顺序喂模板通知与状态帧 → 等过扣住时限 → 收集结果。
    private func run(
        role: WSRole,
        tracked: RunOrderStatus,
        eventType: String,
        body: String,
        from: RunOrderStatus,
        to: RunOrderStatus,
        arrival: Arrival,
        closeCause: String? = nil,
        envelopeCarriesOrderID: Bool = false
    ) async -> Outcome {
        let coordinator = AppRealtimeCoordinator(notificationDuration: 60, lifecycleHoldDelay: holdDelay)
        let service = WebSocketService()
        coordinator.attach(to: service, role: role)
        coordinator.registerActiveOrder(orderID, status: tracked)
        var updates: [RunOrderStatus] = []
        let cancellable = coordinator.statusUpdatePublisher.sink { updates.append($0.toStatus) }
        defer { cancellable.cancel() }

        let template = WSAppNotification(
            type: WSMessageType.appNotification.rawValue, eventId: 1, messageId: UUID().uuidString,
            eventType: eventType, title: nil, body: body, ttsText: body, priority: "HIGH",
            timestamp: "2026-12-05T12:00:00", orderId: envelopeCarriesOrderID ? orderID : nil, closeCause: closeCause
        )
        let status = WSOrderStatusChanged(
            type: WSMessageType.orderStatusChanged.rawValue, messageId: UUID().uuidString, orderId: orderID,
            fromStatus: from.rawValue, toStatus: to.rawValue, message: nil, ttsText: nil, priority: "NORMAL",
            timestamp: "2026-12-05T12:00:00"
        )
        switch arrival {
        case .templateFirst:
            service.simulateIncomingEventForTesting(.notification(template))
            service.simulateIncomingEventForTesting(.orderStatusChanged(status))
        case .statusFirst:
            service.simulateIncomingEventForTesting(.orderStatusChanged(status))
            service.simulateIncomingEventForTesting(.notification(template))
        }
        // 扣住时限过完再看：被扣住又没配上的通知这时已经弹出，配上的不会再冒出来。
        try? await Task.sleep(nanoseconds: UInt64(holdDelay * 6 * 1_000_000_000))

        let banners = ([coordinator.currentNotification] + coordinator.queuedNotifications).compactMap { $0?.displayText }
        return Outcome(
            banners: banners, updates: updates, heldCount: coordinator.heldLifecycleNotifications.count,
            refreshRequested: coordinator.pendingOrderRefreshIDs.contains(orderID)
        )
    }

    /// 生命周期通知：两种顺序都不弹横幅，状态变化只来一次，没有残留的扣住项。
    private func assertPaired(
        role: WSRole, tracked: RunOrderStatus, eventType: String,
        from: RunOrderStatus, to: RunOrderStatus, file: StaticString = #filePath, line: UInt = #line
    ) async {
        for arrival in Arrival.allCases {
            let outcome = await run(
                role: role, tracked: tracked, eventType: eventType, body: "模板正文", from: from, to: to, arrival: arrival
            )
            XCTAssertEqual(outcome.banners, [], "\(eventType) \(arrival)：订单页会播，横幅不该再弹", file: file, line: line)
            XCTAssertEqual(outcome.updates, [to], "\(eventType) \(arrival)：状态变化只发一次", file: file, line: line)
            XCTAssertEqual(outcome.heldCount, 0, "\(eventType) \(arrival)：不留扣住项", file: file, line: line)
        }
    }

    /// 非生命周期通知：两种顺序都恰好弹一条，状态变化只来一次。
    private func assertShownOnce(
        role: WSRole, tracked: RunOrderStatus, eventType: String,
        from: RunOrderStatus, to: RunOrderStatus, closeCause: String? = nil,
        refreshes: Bool = false, file: StaticString = #filePath, line: UInt = #line
    ) async {
        for arrival in Arrival.allCases {
            let outcome = await run(
                role: role, tracked: tracked, eventType: eventType, body: "模板正文", from: from, to: to,
                arrival: arrival, closeCause: closeCause, envelopeCarriesOrderID: refreshes
            )
            XCTAssertEqual(outcome.banners, ["模板正文"], "\(eventType) \(arrival)：不在压制表里，恰好弹一条", file: file, line: line)
            XCTAssertEqual(outcome.updates, [to], "\(eventType) \(arrival)：状态变化只发一次", file: file, line: line)
            XCTAssertEqual(outcome.heldCount, 0, file: file, line: line)
            if refreshes {
                XCTAssertTrue(outcome.refreshRequested, "\(eventType) \(arrival)：通知要触发订单重拉", file: file, line: line)
            }
        }
    }

    // MARK: - 盲人端

    /// 派单（接单）：`ORDER_ACCEPTED` ↔ `PENDING_MATCH → PENDING_ACCEPT`。
    func testBlindDispatchAcceptedTemplateAndStatusFrameInEitherOrder() async {
        await assertPaired(
            role: .blind, tracked: .pendingMatch, eventType: "ORDER_ACCEPTED", from: .pendingMatch, to: .pendingAccept
        )
    }

    /// 重新匹配：`REMATCHING` ↔ `PENDING_ACCEPT → REMATCHING`。
    func testBlindRematchingTemplateAndStatusFrameInEitherOrder() async {
        await assertPaired(
            role: .blind, tracked: .pendingAccept, eventType: "REMATCHING", from: .pendingAccept, to: .rematching
        )
    }

    /// 客服结单：`ORDER_CLOSED_BY_CS` 不在压制表里，横幅必须出一条（订单页那句通用「已取消」不说「客服结束了」）。
    func testBlindCustomerServiceCloseShowsBannerOnceInEitherOrder() async {
        await assertShownOnce(
            role: .blind, tracked: .inProgress, eventType: "ORDER_CLOSED_BY_CS", from: .inProgress, to: .cancelled
        )
    }

    /// end-waiting：`ORDER_WAIT_ENDED` 不在压制表里，横幅出一条，并触发订单重拉。
    func testBlindWaitEndedShowsBannerOnceAndRefreshesInEitherOrder() async {
        await assertShownOnce(
            role: .blind, tracked: .driverArrived, eventType: "ORDER_WAIT_ENDED", from: .driverArrived, to: .cancelled,
            refreshes: true
        )
    }

    // MARK: - 陪跑员端

    /// 盲人取消：`ORDER_CANCELLED_BY_BLIND` ↔ `PENDING_ACCEPT → CANCELLED`。订单页会播「对方已取消」，横幅压掉。
    func testVolunteerBlindCancelTemplateAndStatusFrameInEitherOrder() async {
        await assertPaired(
            role: .volunteer, tracked: .pendingAccept, eventType: "ORDER_CANCELLED_BY_BLIND", from: .pendingAccept, to: .cancelled
        )
    }

    /// 盲人临近开跑取消：`ORDER_CANCELLED_BY_BLIND_NEAR_START` 带「别白跑一趟」之类的专属话，不在压制表里，必须弹。
    func testVolunteerBlindCancelNearStartShowsBannerOnceInEitherOrder() async {
        await assertShownOnce(
            role: .volunteer, tracked: .pendingAccept, eventType: "ORDER_CANCELLED_BY_BLIND_NEAR_START",
            from: .pendingAccept, to: .cancelled
        )
    }

    /// 通话磨合关闭：`INTRO_CALL_CLOSED`（带 `orderId`）+ `PENDING_INTRO_CALL → PENDING_MATCH`。横幅一条，触发重拉。
    func testVolunteerIntroCallClosedShowsBannerOnceAndRefreshesInEitherOrder() async {
        await assertShownOnce(
            role: .volunteer, tracked: .pendingIntroCall, eventType: "INTRO_CALL_CLOSED",
            from: .pendingIntroCall, to: .pendingMatch, closeCause: "ROUND_ENDED", refreshes: true
        )
    }

    // MARK: - backend#1119：`ORDER_VOLUNTEER_RELEASED`

    /// 系统摘人后订单直接结束：陪跑员收到 `ORDER_VOLUNTEER_RELEASED`，同时到一条状态帧（→ `CANCELLED` / `NO_VOLUNTEER`）。
    /// 它不在压制表里：订单页那句通用「此订单已取消 / 已结束」不说「不用再前往集合点」，横幅必须出一条，两种顺序都一样。
    func testVolunteerReleasedShowsBannerOnceWhenOrderCancelledInEitherOrder() async {
        await assertShownOnce(
            role: .volunteer, tracked: .rematching, eventType: "ORDER_VOLUNTEER_RELEASED",
            from: .rematching, to: .cancelled
        )
    }

    func testVolunteerReleasedShowsBannerOnceWhenOrderEndsWithNoVolunteerInEitherOrder() async {
        await assertShownOnce(
            role: .volunteer, tracked: .pendingIntroCall, eventType: "ORDER_VOLUNTEER_RELEASED",
            from: .pendingIntroCall, to: .noVolunteer
        )
    }

    /// 标题、正文、朗读文本、优先级都照后端给的走；手上有一张进行中的单也不被吞。
    func testVolunteerReleasedKeepsBackendTitleBodySpeechAndHighPriority() async throws {
        let json = """
        {"type":"APP_NOTIFICATION","eventId":5,"messageId":"\(UUID().uuidString)","eventType":"ORDER_VOLUNTEER_RELEASED",
         "title":"此订单不用你陪跑了","body":"系统已经结束你在此订单的陪跑，不用再前往集合点。",
         "ttsText":"系统已经结束你在此订单的陪跑，不用再前往集合点。","priority":"HIGH","timestamp":"2026-12-05T12:00:00"}
        """
        let message = try JSONDecoder().decode(WSAppNotification.self, from: Data(json.utf8))
        let coordinator = AppRealtimeCoordinator(notificationDuration: 60, lifecycleHoldDelay: holdDelay)
        let service = WebSocketService()
        coordinator.attach(to: service, role: .volunteer)
        coordinator.registerActiveOrder(orderID, status: .driverEnRoute)

        service.simulateIncomingEventForTesting(.notification(message))
        await Task.yield()

        let banner = try XCTUnwrap(coordinator.currentNotification)
        XCTAssertEqual(banner.title, "此订单不用你陪跑了")
        XCTAssertEqual(banner.displayText, "系统已经结束你在此订单的陪跑，不用再前往集合点。")
        XCTAssertEqual(banner.speechText, "系统已经结束你在此订单的陪跑，不用再前往集合点。")
        XCTAssertEqual(banner.priority, .high)
        XCTAssertNil(AppRealtimeCoordinator.lifecycleStatus(forEventType: "ORDER_VOLUNTEER_RELEASED"), "不许进压制表")
    }

    /// 通知的 `eventType` 是开放字符串：客户端还不认识的事件不丢、不让整条解码失败，照常出横幅。
    func testUnknownFutureEventTypeStillShowsItsBanner() async throws {
        let json = """
        {"type":"APP_NOTIFICATION","eventId":6,"eventType":"SOME_FUTURE_EVENT","title":null,
         "body":"一条还不认识的事件","ttsText":null,"priority":"HIGH","timestamp":"2026-12-05T12:00:00"}
        """
        let message = try JSONDecoder().decode(WSAppNotification.self, from: Data(json.utf8))
        let coordinator = AppRealtimeCoordinator(notificationDuration: 60, lifecycleHoldDelay: holdDelay)
        let service = WebSocketService()
        coordinator.attach(to: service, role: .volunteer)
        coordinator.registerActiveOrder(orderID, status: .driverEnRoute)

        service.simulateIncomingEventForTesting(.notification(message))
        await Task.yield()

        XCTAssertEqual(coordinator.currentNotification?.displayText, "一条还不认识的事件")
    }
}
