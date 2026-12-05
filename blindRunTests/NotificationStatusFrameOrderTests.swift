import XCTest
@testable import blindRun

/// 后端 #1111（PR #1114）把 `ORDER_STATUS_CHANGED` 改到事务提交后才发：同一事务里的模板通知
/// （`APP_NOTIFICATION`）现在**先到**，状态帧后到。此前按路径各不相同（`end-waiting`、盲人取消是状态帧在前）。
/// 后端 #1117 可能还会再调整模板通知的时机，所以这里两种先后都钉，代码不许依赖其中一种。
///
/// 判据（`AppRealtimeCoordinator+LifecycleSuppression.swift`）：生命周期那 8 种通知与它配对的状态帧，
/// 先到的等后到的——通知先到就扣住等状态帧，状态帧先到就记下来等通知。两种先后都只压一条、不多播也不漏播。
///
/// 另钉两条不属于那 8 种的通知：`ORDER_VOLUNTEER_RELEASED`（后端 #1109，陪跑员端）与 `INTRO_CALL_CLOSED`
/// （后端 #1055，同一事务里先于状态帧发出）。它们不配对，无论状态帧在前在后都要播一次。
@MainActor
final class NotificationStatusFrameOrderTests: XCTestCase {
    private let holdDelay: TimeInterval = 0.05

    private struct Pair {
        let eventType: String
        let from: RunOrderStatus
        let to: RunOrderStatus
    }

    /// 生命周期通知 ↔ 它宣布的状态变化（`lifecycleStatus(forEventType:)` 那张表，后端 `docs/websocket-protocol.md` §2.2 / §3.2）。
    private static let pairs: [Pair] = [
        Pair(eventType: "ORDER_ACCEPTED", from: .pendingMatch, to: .pendingAccept),
        Pair(eventType: "DRIVER_EN_ROUTE", from: .pendingAccept, to: .driverEnRoute),
        Pair(eventType: "DRIVER_ARRIVED", from: .driverEnRoute, to: .driverArrived),
        Pair(eventType: "ORDER_COMPLETED", from: .inProgress, to: .completed),
        Pair(eventType: "ORDER_AUTO_CANCELLED", from: .pendingMatch, to: .cancelled),
        Pair(eventType: "ORDER_CANCELLED_BY_BLIND", from: .pendingAccept, to: .cancelled),
        Pair(eventType: "REMATCHING", from: .driverEnRoute, to: .rematching),
        Pair(eventType: "NO_VOLUNTEER_AVAILABLE", from: .pendingMatch, to: .noVolunteer)
    ]

    private func makeCoordinator(role: WSRole) -> (AppRealtimeCoordinator, WebSocketService) {
        let coordinator = AppRealtimeCoordinator(notificationDuration: 60, lifecycleHoldDelay: holdDelay)
        let service = WebSocketService()
        coordinator.attach(to: service, role: role)
        return (coordinator, service)
    }

    private func notification(_ eventType: String, orderId: Int64? = nil, messageId: String? = nil) -> WSAppNotification {
        WSAppNotification(
            type: WSMessageType.appNotification.rawValue, eventId: nil, messageId: messageId ?? "msg-\(eventType)",
            eventType: eventType, title: nil, body: "\(eventType) 正文", ttsText: "\(eventType) 口播",
            priority: "HIGH", timestamp: "2026-12-05T10:00:00", orderId: orderId
        )
    }

    private func statusFrame(order: Int64, from: RunOrderStatus, to: RunOrderStatus) -> WSOrderStatusChanged {
        WSOrderStatusChanged(
            type: WSMessageType.orderStatusChanged.rawValue,
            messageId: UUID().uuidString, orderId: order,
            fromStatus: from.rawValue, toStatus: to.rawValue, message: nil, ttsText: nil, priority: "NORMAL",
            timestamp: "2026-12-05T10:00:00"
        )
    }

    private func settle() async {
        try? await Task.sleep(nanoseconds: UInt64(holdDelay * 4 * 1_000_000_000))
    }

    private func assertNothingShown(_ coordinator: AppRealtimeCoordinator, _ message: String) {
        XCTAssertNil(coordinator.currentNotification, message)
        XCTAssertTrue(coordinator.queuedNotifications.isEmpty, message)
    }

    // MARK: - 生命周期通知：两种先后都只压一次

    /// #1111 之后的常态：模板通知先到，状态帧后到。订单页会播状态变化，横幅不该再念一遍。
    func testNotificationFirstThenStatusFrameIsSuppressedOnce() async {
        for role in [WSRole.blind, .volunteer] {
            for pair in Self.pairs {
                for envelopeOrderId in [nil, Int64(1)] {
                let (coordinator, service) = makeCoordinator(role: role)
                coordinator.registerActiveOrder(1, status: pair.from)

                service.simulateIncomingEventForTesting(.notification(notification(pair.eventType, orderId: envelopeOrderId)))
                service.simulateIncomingEventForTesting(.orderStatusChanged(statusFrame(order: 1, from: pair.from, to: pair.to)))
                await settle()

                assertNothingShown(coordinator, "\(role) \(pair.eventType) orderId=\(String(describing: envelopeOrderId))：先通知后状态帧，横幅多播了")
                }
            }
        }
    }

    /// #1111 之前 `end-waiting`、盲人取消的顺序：状态帧先到，通知后到。同样只压一次。
    func testStatusFrameFirstThenNotificationIsSuppressedOnce() async {
        for role in [WSRole.blind, .volunteer] {
            for pair in Self.pairs {
                for envelopeOrderId in [nil, Int64(1)] {
                let (coordinator, service) = makeCoordinator(role: role)
                coordinator.registerActiveOrder(1, status: pair.from)

                service.simulateIncomingEventForTesting(.orderStatusChanged(statusFrame(order: 1, from: pair.from, to: pair.to)))
                service.simulateIncomingEventForTesting(.notification(notification(pair.eventType, orderId: envelopeOrderId)))
                await settle()

                assertNothingShown(coordinator, "\(role) \(pair.eventType) orderId=\(String(describing: envelopeOrderId))：先状态帧后通知，横幅多播了")
                }
            }
        }
    }

    /// 事务回滚时后端不发状态帧，可通知若已先发出就只剩通知（#1111 防的是反过来：状态帧发出而事务没提交）。
    /// 通知扣住等不到状态帧，到点必须照常弹出，不能因为等配对而漏播。
    func testNotificationWithoutStatusFrameIsStillSpokenAfterTheHold() async {
        for pair in Self.pairs {
            let (coordinator, service) = makeCoordinator(role: .volunteer)
            coordinator.registerActiveOrder(1, status: pair.from)

            service.simulateIncomingEventForTesting(.notification(notification(pair.eventType)))
            await settle()

            XCTAssertEqual(coordinator.currentNotification?.displayText, "\(pair.eventType) 正文", "\(pair.eventType) 漏播")
        }
    }

    /// 一条状态帧只配一条通知：先到的两条通知里，只有第一条被压。
    func testTwoNotificationsBeforeOneStatusFrameSuppressOnlyOne() async {
        let (coordinator, service) = makeCoordinator(role: .blind)
        coordinator.registerActiveOrder(1, status: .pendingMatch)

        service.simulateIncomingEventForTesting(.notification(notification("ORDER_AUTO_CANCELLED", messageId: "msg-a")))
        service.simulateIncomingEventForTesting(.notification(notification("ORDER_AUTO_CANCELLED", messageId: "msg-b")))
        service.simulateIncomingEventForTesting(.orderStatusChanged(statusFrame(order: 1, from: .pendingMatch, to: .cancelled)))
        await settle()

        XCTAssertEqual(coordinator.currentNotification?.displayText, "ORDER_AUTO_CANCELLED 正文", "第二条没有状态帧可配，要播")
    }

    // MARK: - ORDER_VOLUNTEER_RELEASED（#1119）

    private static let releasedBody = "此订单不用你陪跑了"
    private static let releasedTTS = "系统已经结束你在此订单的陪跑，不用再前往集合点。"

    private func released() -> WSAppNotification {
        WSAppNotification(
            type: WSMessageType.appNotification.rawValue, eventId: nil, messageId: "released-1",
            eventType: "ORDER_VOLUNTEER_RELEASED", title: Self.releasedBody, body: Self.releasedBody,
            ttsText: Self.releasedTTS, priority: "HIGH", timestamp: "2026-12-05T10:00:00"
        )
    }

    /// 它不是生命周期通知：进了 `lifecycleStatus` 那张表，就会被「有订单在跟 ⇒ 配对压掉」整条吞掉。
    func testReleasedIsNotALifecycleTemplateAndIsASafetyEvent() {
        XCTAssertNil(AppRealtimeCoordinator.lifecycleStatus(forEventType: "ORDER_VOLUNTEER_RELEASED"))
        XCTAssertTrue(AppRealtimeCoordinator.isSafetyEventType("ORDER_VOLUNTEER_RELEASED"))
        XCTAssertTrue(
            AppRealtimeCoordinator.keepsVolunteerSpeech(forEventType: "ORDER_VOLUNTEER_RELEASED"),
            "陪跑员关了语音也要念：他可能正在去集合点的路上"
        )
    }

    /// 通知先到、状态帧（→ CANCELLED / NO_VOLUNTEER）后到，以及反过来：都播一次，正文与口播取后端原文。
    func testReleasedIsSpokenOnceWhicheverArrivesFirst() async {
        let cases: [(from: RunOrderStatus, to: RunOrderStatus)] = [
            (.driverEnRoute, .cancelled), (.driverArrived, .cancelled), (.pendingIntroCall, .noVolunteer), (.scheduledConfirmed, .rematching)
        ]
        for (statusFirst, label) in [(false, "通知先到"), (true, "状态帧先到")] {
            for step in cases {
                let (coordinator, service) = makeCoordinator(role: .volunteer)
                coordinator.registerActiveOrder(1, status: step.from)
                let frame = WSIncomingEvent.orderStatusChanged(statusFrame(order: 1, from: step.from, to: step.to))

                if statusFirst { service.simulateIncomingEventForTesting(frame) }
                service.simulateIncomingEventForTesting(.notification(released()))
                if !statusFirst { service.simulateIncomingEventForTesting(frame) }
                await settle()

                let shown = coordinator.currentNotification
                XCTAssertEqual(shown?.displayText, Self.releasedBody, "\(label) \(step.from)→\(step.to)：漏播")
                XCTAssertEqual(shown?.speechText, Self.releasedTTS, "\(label) \(step.from)→\(step.to)")
                XCTAssertEqual(shown?.priority, .high)
                XCTAssertEqual(shown?.isSafetyEvent, true)
                XCTAssertEqual(shown?.keepsVolunteerSpeech, true)
                XCTAssertTrue(coordinator.queuedNotifications.isEmpty, "\(label) \(step.from)→\(step.to)：多播了")
            }
        }
    }

    /// 重连补读走另一条构造路径，同样按安全提醒呈现、陪跑员关语音也念。
    func testReleasedFromCatchUpKeepsSafetyPresentation() {
        let coordinator = AppRealtimeCoordinator(notificationDuration: 60)
        coordinator.ingestCatchUp([
            MissedNotificationResponse(
                id: 9_119, eventType: "ORDER_VOLUNTEER_RELEASED", body: Self.releasedBody, ttsText: Self.releasedTTS,
                priority: "HIGH", sentAt: "2026-12-05T10:00:00", orderId: 7
            )
        ])

        XCTAssertEqual(coordinator.currentNotification?.speechText, Self.releasedTTS)
        XCTAssertEqual(coordinator.currentNotification?.isSafetyEvent, true)
        XCTAssertEqual(coordinator.currentNotification?.keepsVolunteerSpeech, true)
    }

    // MARK: - INTRO_CALL_CLOSED（#1116 补充）

    /// 同一事务里 `INTRO_CALL_CLOSED` 现在先于状态帧到。它不配对，要播一次；订单要被重拉，
    /// 不管状态帧来不来、先来还是后来。
    func testIntroCallClosedIsSpokenOnceAndRequestsRefreshWhicheverArrivesFirst() async {
        for statusFirst in [false, true] {
            let (coordinator, service) = makeCoordinator(role: .volunteer)
            coordinator.registerActiveOrder(1, status: .pendingIntroCall)
            let frame = WSIncomingEvent.orderStatusChanged(statusFrame(order: 1, from: .pendingIntroCall, to: .rematching))

            if statusFirst { service.simulateIncomingEventForTesting(frame) }
            service.simulateIncomingEventForTesting(.notification(notification("INTRO_CALL_CLOSED", orderId: 1)))
            await Task.yield()
            XCTAssertNotNil(coordinator.pendingOrderRefreshRequests[1], "statusFirst=\(statusFirst)：通知没触发重拉")
            if !statusFirst { service.simulateIncomingEventForTesting(frame) }
            await settle()

            XCTAssertEqual(coordinator.currentNotification?.displayText, "INTRO_CALL_CLOSED 正文", "statusFirst=\(statusFirst)")
            XCTAssertTrue(coordinator.queuedNotifications.isEmpty, "statusFirst=\(statusFirst)：多播了")
        }
    }

    /// 通知先到、状态帧一直没到（#1111 回滚的另一半）：重拉照发，页面不依赖那条状态帧。
    func testIntroCallClosedWithoutStatusFrameStillRefreshes() async {
        let (coordinator, service) = makeCoordinator(role: .volunteer)
        coordinator.registerActiveOrder(1, status: .pendingIntroCall)

        service.simulateIncomingEventForTesting(.notification(notification("INTRO_CALL_CLOSED", orderId: 1)))
        await Task.yield()

        XCTAssertNotNil(coordinator.pendingOrderRefreshRequests[1])
    }
}
