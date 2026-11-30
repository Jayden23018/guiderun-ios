import CoreLocation
import XCTest
@testable import blindRun

/// 后端新增、客户端不认识的订单状态（`.unknown`）下陪跑会话跑不跑（#609，
/// OpenSpec `keep-escort-session-through-unknown-status`）。
/// 规则：已经在跑就沿用上一个已知态继续跑，有时间上限；没在跑就不启动。
@MainActor
final class LiveEscortUnknownStatusTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - 纯判定 `LiveEscortStatusMemory`

    func testUnknownDuringRunningSessionKeepsRunningWithLastKnownStatus() {
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .inProgress, plannedEnd: Self.backendString(t0.addingTimeInterval(3_600)), now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0.addingTimeInterval(60))

        XCTAssertTrue(memory.runsSession(now: t0.addingTimeInterval(120)), "已经在跑时遇到不认识的状态，不许静默停掉位置上报")
        XCTAssertEqual(memory.sessionStatus(now: t0.addingTimeInterval(120)), .inProgress, "按上一个已知态跑，跑步中的增强定位与记步不变")
    }

    func testUnknownWithoutRunningSessionDoesNotStart() {
        var first = LiveEscortStatusMemory()
        first.observe(orderID: 1, status: .unknown, plannedEnd: Self.backendString(t0.addingTimeInterval(3_600)), now: t0)
        XCTAssertFalse(first.runsSession(now: t0), "这一单第一次就是不认识的状态：没有依据，不启动")

        var accepted = LiveEscortStatusMemory()
        accepted.observe(orderID: 2, status: .pendingAccept, plannedEnd: nil, now: t0)
        accepted.observe(orderID: 2, status: .unknown, plannedEnd: nil, now: t0)
        XCTAssertFalse(accepted.runsSession(now: t0), "上一个已知态不跑会话，`.unknown` 也不能让它跑起来")
        XCTAssertEqual(accepted.sessionStatus(now: t0), .unknown)

        // 对照：同样两步，上一个已知态换成会跑的，就跑。证明上面的 false 不是判定整个失效。
        var enRoute = LiveEscortStatusMemory()
        enRoute.observe(orderID: 3, status: .driverEnRoute, plannedEnd: nil, now: t0)
        enRoute.observe(orderID: 3, status: .unknown, plannedEnd: nil, now: t0)
        XCTAssertTrue(enRoute.runsSession(now: t0))
    }

    func testUnknownStopsOneHourAfterPlannedEnd() {
        let plannedEnd = t0.addingTimeInterval(30 * 60)
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .inProgress, plannedEnd: Self.backendString(plannedEnd), now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0.addingTimeInterval(10 * 60))

        // 边界取在「正确实现」与「常见写错」之间：差一秒还在跑、整点停；只看 plannedEnd 不加 60 分钟的写法会在前一条就判 false。
        XCTAssertTrue(memory.runsSession(now: plannedEnd.addingTimeInterval(3_599)))
        XCTAssertFalse(memory.runsSession(now: plannedEnd.addingTimeInterval(3_600)), "后端 plannedEnd + 60 分钟自动完成，过了这一刻不再沿用")
        XCTAssertEqual(memory.sessionStatus(now: plannedEnd.addingTimeInterval(3_600)), .unknown, "到期后不再冒充跑步中")
    }

    func testUnknownWithoutPlannedEndStopsAtFallbackCap() {
        let unknownAt = t0.addingTimeInterval(60)
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .driverArrived, plannedEnd: nil, now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: "", now: unknownAt)

        XCTAssertTrue(memory.runsSession(now: unknownAt.addingTimeInterval(359 * 60)))
        XCTAssertFalse(memory.runsSession(now: unknownAt.addingTimeInterval(360 * 60)), "没有结束时间时从第一次见到 `.unknown` 起最多 360 分钟")
    }

    func testRepeatedUnknownDoesNotRestartTheClockButKnownStatusDoes() {
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .inProgress, plannedEnd: nil, now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0.addingTimeInterval(300 * 60))
        XCTAssertFalse(memory.runsSession(now: t0.addingTimeInterval(360 * 60)), "连续的 `.unknown` 不续命")

        memory.observe(orderID: 1, status: .inProgress, plannedEnd: nil, now: t0.addingTimeInterval(361 * 60))
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0.addingTimeInterval(362 * 60))
        XCTAssertTrue(memory.runsSession(now: t0.addingTimeInterval(363 * 60)), "中间回到过已知的跑步态，新一段 `.unknown` 重新计时")
    }

    func testUnknownThenKnownTerminalStops() {
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .inProgress, plannedEnd: nil, now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0)
        XCTAssertTrue(memory.runsSession(now: t0))

        memory.observe(orderID: 1, status: .completed, plannedEnd: nil, now: t0)
        XCTAssertFalse(memory.runsSession(now: t0))
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0)
        XCTAssertFalse(memory.runsSession(now: t0), "已知的结束态之后再来 `.unknown`，不能把会话拉回来")
    }

    func testOrderChangeDropsPreviousOrdersKnownStatus() {
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .inProgress, plannedEnd: nil, now: t0)
        memory.observe(orderID: 2, status: .unknown, plannedEnd: nil, now: t0)
        XCTAssertFalse(memory.runsSession(now: t0), "上一单的跑步态不能替这一单作主")
    }

    func testLaterUpdateWithoutPlannedEndKeepsTheKnownOne() {
        let plannedEnd = t0.addingTimeInterval(30 * 60)
        var memory = LiveEscortStatusMemory()
        memory.observe(orderID: 1, status: .inProgress, plannedEnd: Self.backendString(plannedEnd), now: t0)
        memory.observe(orderID: 1, status: .unknown, plannedEnd: nil, now: t0)
        XCTAssertEqual(memory.unknownDeadline, plannedEnd.addingTimeInterval(3_600))
    }

    // MARK: - 协调器接线

    func testCoordinatorKeepsRunningSessionThroughUnknownStatus() async {
        let harness = makeHarness(reportInterval: 0.05)
        harness.coordinator.updateOwnedOrder(orderID: 41, status: .inProgress, plannedEnd: Self.backendString(Date().addingTimeInterval(3_600)))
        let started = await waitUntil { harness.recorder.started == [41] && harness.location.escortLocationMode == .running }
        XCTAssertTrue(started)

        harness.coordinator.updateOwnedOrder(orderID: 41, status: .unknown)
        let sentBefore = harness.sent.count
        let keptSending = await waitUntil { harness.sent.count >= sentBefore + 3 }

        XCTAssertTrue(keptSending, "`.unknown` 下位置上报要继续：\(harness.sent.count - sentBefore) 次")
        XCTAssertTrue(harness.coordinator.isSessionEligible)
        XCTAssertEqual(harness.location.escortLocationMode, .running, "保持跑步中的增强定位")
        XCTAssertTrue(harness.recorder.isRunning, "不重启记步：步数是本次跑步起的累计值，停一次就断了")
        XCTAssertEqual(harness.coordinator.activeStatus, .unknown, "对外发布的仍是真实状态")
        withExtendedLifetime(harness) {}
    }

    func testCoordinatorDoesNotStartSessionFromUnknownStatus() async {
        let harness = makeHarness(reportInterval: 0.05)
        harness.coordinator.updateOwnedOrder(orderID: 42, status: .unknown, plannedEnd: Self.backendString(Date().addingTimeInterval(3_600)))
        try? await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertFalse(harness.coordinator.isSessionEligible)
        XCTAssertEqual(harness.sent.count, 0)
        XCTAssertEqual(harness.location.escortLocationMode, .off)
        XCTAssertEqual(harness.coordinator.activeOrderID, 42, "订单照样登记，只是不起会话")

        // 正面对照：同一个夹具换成已知的跑步态就会发，证明上面的 0 不是夹具没接上。
        harness.coordinator.updateOwnedOrder(orderID: 42, status: .inProgress)
        let sent = await waitUntil { harness.sent.count >= 1 }
        XCTAssertTrue(sent)
        withExtendedLifetime(harness) {}
    }

    func testCoordinatorStopsUnknownSessionWhenTheCapPassesWhileRunning() async {
        let harness = makeHarness(reportInterval: 0.05)
        // 判据的时钟换成手拨的，上限 = plannedEnd + 60 分钟由测试直接拨过去，不靠真实等待。
        var clock = t0
        harness.coordinator.now = { clock }
        let plannedEnd = t0.addingTimeInterval(30 * 60)
        harness.coordinator.updateOwnedOrder(orderID: 43, status: .inProgress, plannedEnd: Self.backendString(plannedEnd))
        let started = await waitUntil { harness.location.escortLocationMode == .running }
        XCTAssertTrue(started)

        clock = t0.addingTimeInterval(10 * 60)
        harness.coordinator.updateOwnedOrder(orderID: 43, status: .unknown)
        clock = plannedEnd.addingTimeInterval(3_599)
        let sentBefore = harness.sent.count
        let keptSending = await waitUntil { harness.sent.count >= sentBefore + 2 }
        XCTAssertTrue(keptSending, "差一秒到上限时还在发位置")
        XCTAssertEqual(harness.location.escortLocationMode, .running)

        clock = plannedEnd.addingTimeInterval(3_600)
        let stopped = await waitUntil { harness.location.escortLocationMode == .off }

        XCTAssertTrue(stopped, "到上限后上报循环要发现并拆掉会话")
        XCTAssertFalse(harness.coordinator.isSessionEligible)
        XCTAssertFalse(harness.recorder.isRunning)
        XCTAssertEqual(harness.coordinator.healthState, .idle)
        let sentAfterStop = harness.sent.count
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(harness.sent.count, sentAfterStop, "拆掉之后不再发位置")
        withExtendedLifetime(harness) {}
    }

    func testCoordinatorKnownRunningStatusIgnoresAPastPlannedEnd() async {
        // 已知态只认后端 status，不拿 plannedEnd 和本机时间比（归档变更 surface-planned-end-and-overdue-alert D5）。
        let harness = makeHarness(reportInterval: 0.05)
        harness.coordinator.updateOwnedOrder(orderID: 44, status: .inProgress, plannedEnd: Self.backendString(Date().addingTimeInterval(-5 * 3_600)))
        let started = await waitUntil { harness.sent.count >= 1 }
        XCTAssertTrue(started)
        XCTAssertTrue(harness.coordinator.isSessionEligible)

        harness.coordinator.updateOwnedOrder(orderID: 44, status: .unknown)
        XCTAssertFalse(harness.coordinator.isSessionEligible, "进 `.unknown` 时已经过了上限：不沿用")
        let stopped = await waitUntil { harness.location.escortLocationMode == .off }
        XCTAssertTrue(stopped)
        withExtendedLifetime(harness) {}
    }

    func testCoordinatorEndsSessionWhenUnknownTurnsIntoKnownTerminal() async {
        let harness = makeHarness(reportInterval: 0.05)
        harness.coordinator.updateOwnedOrder(orderID: 45, status: .driverEnRoute)
        harness.coordinator.updateOwnedOrder(orderID: 45, status: .unknown)
        let sharing = await waitUntil { harness.location.escortLocationMode == .sharing }
        XCTAssertTrue(sharing)

        harness.coordinator.updateOwnedOrder(orderID: 45, status: .cancelled)
        let stopped = await waitUntil { harness.location.escortLocationMode == .off }

        XCTAssertTrue(stopped)
        XCTAssertNil(harness.coordinator.activeOrderID)
        XCTAssertFalse(harness.coordinator.isSessionEligible)
        withExtendedLifetime(harness) {}
    }

    // MARK: - 夹具

    private final class Harness {
        let coordinator: LiveEscortSessionCoordinator
        let recorder: UnknownStatusMotionRecorder
        let service: WebSocketService
        let location: LocationService
        let sentBox: SentBox
        var sent: [Int] { sentBox.values }

        init(coordinator: LiveEscortSessionCoordinator, recorder: UnknownStatusMotionRecorder,
             service: WebSocketService, location: LocationService, sentBox: SentBox) {
            self.coordinator = coordinator
            self.recorder = recorder
            self.service = service
            self.location = location
            self.sentBox = sentBox
        }
    }

    private final class SentBox {
        var values: [Int] = []
    }

    /// 返回值里带上 `configure` 传进去的每一个对象（协调器对 WS 与定位是 weak 引用）。
    private func makeHarness(reportInterval: TimeInterval) -> Harness {
        let recorder = UnknownStatusMotionRecorder()
        let sentBox = SentBox()
        let coordinator = LiveEscortSessionCoordinator(
            realtimeCoordinator: AppRealtimeCoordinator(),
            reportInterval: reportInterval,
            motionRecorder: recorder,
            sendLocation: { _, _, _ in sentBox.values.append(sentBox.values.count) }
        )
        let service = WebSocketService()
        service.simulateConnectionStateForTesting(.connected)
        let location = LocationService()
        location.simulateDeviceLocationForTesting(CLLocationCoordinate2D(latitude: 22.5, longitude: 113.9), capturedAt: Date())
        coordinator.configure(identityKey: "account:blind:token", role: .blind, webSocketService: service, locationService: location)
        return Harness(coordinator: coordinator, recorder: recorder, service: service, location: location, sentBox: sentBox)
    }

    private static func backendString(_ date: Date) -> String {
        DateFormatter.aidRunBackendLocalDateTime.string(from: date)
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }
}

@MainActor
private final class UnknownStatusMotionRecorder: RunMotionRecording {
    var latestSnapshot: RunMotionSnapshot?
    private(set) var started: [Int64] = []
    private(set) var isRunning = false

    func requestAuthorizationIfNeeded() {}

    func start(orderID: Int64) {
        guard started.last != orderID || !isRunning else { return }
        started.append(orderID)
        isRunning = true
    }

    func stop() { isRunning = false }
}
