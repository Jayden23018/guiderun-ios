import XCTest
@testable import blindRun

/// 实时活动接后端推送（backend#950，契约在后端 `docs/live-activity.md` 与 `api_spec.yaml`）。
///
/// 单测里不起真卡（`GuideRunActivityController.isRunningUnderTests`），所以这里守的是不靠真卡的那几样：
/// 1. update token / push-to-start token 什么时候传、传给谁、失败和登出后怎么办；
/// 2. 后端发的 `content-state` 与远程起卡的 `attributes` 能被系统默认解码器解出来（字段名照后端）；
/// 3. 本地更新不把后端刚推的下一屏改回去；
/// 4. 请求路径与请求体的键名。
/// 整类 `@available(iOS 16.2, *)`：看到 `passed=0` 一律当失败查（整类被跳过了）。
@available(iOS 16.2, *)
@MainActor
final class LiveActivityPushTokenTests: XCTestCase {

    private struct UploadFailed: Error {}

    /// 记下每次上传；`failNext` 为真时这一次抛错。
    private final class UploadRecorder: @unchecked Sendable {
        var calls: [(String, String)] = []
        var failNext = false
    }

    // MARK: - update token

    private func makeReporter(_ recorder: UploadRecorder) -> LiveActivityUpdateTokenReporter {
        let reporter = LiveActivityUpdateTokenReporter()
        reporter.upload = { orderID, token in
            if recorder.failNext {
                recorder.failNext = false
                throw UploadFailed()
            }
            recorder.calls.append(("\(orderID)", token))
        }
        return reporter
    }

    func testUploadsTheTokenWithItsOrderWhenTheScreenAcceptsIt() async {
        let recorder = UploadRecorder()
        let reporter = makeReporter(recorder)

        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)

        XCTAssertEqual(recorder.calls.map(\.0), ["42"])
        XCTAssertEqual(recorder.calls.map(\.1), ["ab01"])
        XCTAssertTrue(reporter.isPushDriven(activityID: "card-1"))
    }

    func testHoldsTheTokenUntilTheCardReachesAScreenTheBackendAccepts() async {
        let recorder = UploadRecorder()
        let reporter = makeReporter(recorder)

        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: false)
        XCTAssertTrue(recorder.calls.isEmpty, "后端答 409 的那一屏不传")
        XCTAssertFalse(reporter.isPushDriven(activityID: "card-1"))

        await reporter.retry(activityID: "card-1", acceptsNow: true)
        XCTAssertEqual(recorder.calls.map(\.1), ["ab01"])
    }

    func testSameTokenIsUploadedOnceAndARotatedTokenIsUploadedAgain() async {
        let recorder = UploadRecorder()
        let reporter = makeReporter(recorder)

        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)
        await reporter.retry(activityID: "card-1", acceptsNow: true)
        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)
        XCTAssertEqual(recorder.calls.count, 1, "同一个 token 传成过就不再传")

        await reporter.receive(hexToken: "cd02", activityID: "card-1", orderID: 42, acceptsNow: true)
        XCTAssertEqual(recorder.calls.map(\.1), ["ab01", "cd02"], "系统轮换了 token 要传新的")
    }

    func testAFailedUploadIsRetriedAndTheCardIsNotPushDrivenUntilItSucceeds() async {
        let recorder = UploadRecorder()
        recorder.failNext = true
        let reporter = makeReporter(recorder)

        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)
        XCTAssertTrue(recorder.calls.isEmpty)
        XCTAssertFalse(reporter.isPushDriven(activityID: "card-1"), "没传成时本地照旧说了算")

        await reporter.retry(activityID: "card-1", acceptsNow: true)
        XCTAssertEqual(recorder.calls.map(\.1), ["ab01"])
        XCTAssertTrue(reporter.isPushDriven(activityID: "card-1"))
    }

    func testAfterLogoutTheSameTokenIsUploadedAgain() async {
        let recorder = UploadRecorder()
        let reporter = makeReporter(recorder)
        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)

        reporter.forgetAll()
        XCTAssertFalse(reporter.isPushDriven(activityID: "card-1"))
        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)

        XCTAssertEqual(recorder.calls.count, 2, "登出后后端那份已作废，再登录拿到 token 要重传")
    }

    func testKeptCardTokenIsResentAfterADuplicateIsClosed() async {
        let recorder = UploadRecorder()
        let reporter = makeReporter(recorder)
        await reporter.receive(hexToken: "ab01", activityID: "kept", orderID: 42, acceptsNow: true)

        reporter.markNeedsResend(activityID: "kept")
        await reporter.retry(activityID: "kept", acceptsNow: true)

        XCTAssertEqual(recorder.calls.map(\.1), ["ab01", "ab01"])
    }

    func testCardsAreTrackedSeparately() async {
        let recorder = UploadRecorder()
        let reporter = makeReporter(recorder)
        await reporter.receive(hexToken: "ab01", activityID: "card-1", orderID: 42, acceptsNow: true)
        await reporter.receive(hexToken: "ab01", activityID: "card-2", orderID: 43, acceptsNow: true)

        XCTAssertEqual(recorder.calls.map(\.0), ["42", "43"])
    }

    // MARK: - 哪一屏后端收 token（与后端可传状态表一一对应）

    func testBlindCardUploadsOnEveryScreenExceptTheClosingOnes() {
        let accepting = Set(BlindOrderActivityPhase.allCases.filter(\.acceptsPushToken))
        XCTAssertEqual(accepting, [.matching, .talking, .confirmPlan, .preRun, .enRoute, .arrived])
    }

    // MARK: - push-to-start token

    private func makeStartReporter(
        _ recorder: UploadRecorder,
        context: @escaping () -> LiveActivityPushToStartReporter.Context?
    ) -> LiveActivityPushToStartReporter {
        let reporter = LiveActivityPushToStartReporter()
        reporter.upload = { deviceToken, startToken in
            if recorder.failNext {
                recorder.failNext = false
                throw UploadFailed()
            }
            recorder.calls.append((deviceToken, startToken))
        }
        reporter.context = { context() }
        return reporter
    }

    private func context(_ role: UserRole, user: Int64 = 7, device: String = "dev01") -> LiveActivityPushToStartReporter.Context {
        LiveActivityPushToStartReporter.Context(deviceToken: device, userID: user, role: role, environment: "demoCloud")
    }

    func testRunnerUploadsTheBlindCardStartTokenWithTheDeviceToken() async {
        let recorder = UploadRecorder()
        let reporter = makeStartReporter(recorder) { self.context(.blind) }

        await reporter.receive(hexToken: "guide", for: .guideRun)
        await reporter.receive(hexToken: "blind", for: .blindOrder)

        XCTAssertEqual(recorder.calls.map(\.0), ["dev01"])
        XCTAssertEqual(recorder.calls.map(\.1), ["blind"], "跑者只传盲人卡的，传错类型后端远程起卡会静默失败")
    }

    func testVolunteerUploadsTheGuideCardStartToken() async {
        let recorder = UploadRecorder()
        let reporter = makeStartReporter(recorder) { self.context(.volunteer) }

        await reporter.receive(hexToken: "blind", for: .blindOrder)
        await reporter.receive(hexToken: "guide", for: .guideRun)

        XCTAssertEqual(recorder.calls.map(\.1), ["guide"])
    }

    func testNothingIsUploadedUntilSignedInWithADeviceToken() async {
        let recorder = UploadRecorder()
        var current: LiveActivityPushToStartReporter.Context?
        let reporter = makeStartReporter(recorder) { current }

        await reporter.receive(hexToken: "blind", for: .blindOrder)
        XCTAssertTrue(recorder.calls.isEmpty)

        current = context(.blind)
        await reporter.reportIfNeeded()
        XCTAssertEqual(recorder.calls.map(\.1), ["blind"])
    }

    func testUploadsOnceAndAgainAfterLogoutOrAnyContextChange() async {
        let recorder = UploadRecorder()
        var current = context(.blind)
        let reporter = makeStartReporter(recorder) { current }

        await reporter.receive(hexToken: "blind", for: .blindOrder)
        await reporter.reportIfNeeded()
        XCTAssertEqual(recorder.calls.count, 1, "没变就不重传")

        reporter.forget()
        await reporter.reportIfNeeded()
        XCTAssertEqual(recorder.calls.count, 2, "登出时后端随设备解绑删了它，再登录要重传")

        current = context(.blind, device: "dev02")
        await reporter.reportIfNeeded()
        XCTAssertEqual(recorder.calls.map(\.0), ["dev01", "dev01", "dev02"], "device token 轮换了要重传")
    }

    func testAFailedStartTokenUploadIsRetried() async {
        let recorder = UploadRecorder()
        recorder.failNext = true
        let reporter = makeStartReporter(recorder) { self.context(.blind) }

        await reporter.receive(hexToken: "blind", for: .blindOrder)
        XCTAssertTrue(recorder.calls.isEmpty)
        await reporter.reportIfNeeded()
        XCTAssertEqual(recorder.calls.map(\.1), ["blind"])
    }

    /// 登出前发出、登出后才回来的上传不能记成「传过了」：后端随设备解绑删了它，同一账号再登录要重传。
    func testAnUploadThatLandsAfterLogoutDoesNotCountAsReported() async {
        final class Gate: @unchecked Sendable {
            var release: CheckedContinuation<Void, Never>?
            var uploads = 0
        }
        let gate = Gate()
        let reporter = LiveActivityPushToStartReporter()
        reporter.context = { self.context(.blind) }
        reporter.upload = { _, _ in
            gate.uploads += 1
            if gate.uploads == 1 { await withCheckedContinuation { gate.release = $0 } }
        }
        let first = Task { await reporter.receive(hexToken: "blind", for: .blindOrder) }
        while gate.release == nil { await Task.yield() }

        reporter.forget()
        gate.release?.resume()
        await first.value
        await reporter.reportIfNeeded()

        XCTAssertEqual(gate.uploads, 2)
    }

    func testUnsetRoleHasNoCardKind() {
        XCTAssertNil(LiveActivityPushToStartReporter.kind(for: .unset))
    }

}

/// 同上，后半：后端载荷解码、本地更新与推送不打架、请求形状（拆开只为 SwiftLint 的类型长度上限）。
@available(iOS 16.2, *)
@MainActor
final class LiveActivityPushContractTests: XCTestCase {

    // MARK: - 后端载荷解码（系统用默认 JSONDecoder，日期是 2001 纪元秒）

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// 后端文档「盲人 update（陪跑员出发中）」样例。
    func testDecodesTheBackendBlindEnRouteSample() throws {
        let state = try decode(BlindOrderActivityAttributes.ContentState.self, """
        {"phase":"enRoute","plannedStart":817858800,"confirmDeadline":null,"placeName":"南门石狮子旁",
         "volunteerTopColor":"蓝色","distanceMeters":320,"departureDistanceMeters":1800}
        """)
        XCTAssertEqual(state.phase, .enRoute)
        XCTAssertEqual(state.plannedStart, Date(timeIntervalSince1970: 1_796_166_000), "2001 纪元秒，不是 Unix 秒")
        XCTAssertNil(state.confirmDeadline)
        XCTAssertEqual(state.placeName, "南门石狮子旁")
        XCTAssertEqual(state.volunteerTopColor, "蓝色")
        XCTAssertEqual(state.distanceMeters, 320)
        XCTAssertEqual(state.departureDistanceMeters, 1800)
    }

    func testDecodesTheBackendBlindConfirmPlanFrameWithDeadline() throws {
        let state = try decode(BlindOrderActivityAttributes.ContentState.self, """
        {"phase":"confirmPlan","plannedStart":817858800,"confirmDeadline":817800000,"placeName":"朝阳公园南门",
         "volunteerTopColor":null,"distanceMeters":null,"departureDistanceMeters":null}
        """)
        XCTAssertEqual(state.phase, .confirmPlan)
        XCTAssertEqual(state.confirmDeadline, Date(timeIntervalSinceReferenceDate: 817_800_000))
    }

    /// 后端「管理员强制下线」帧：六个键全是 null。
    func testDecodesTheBlindForcedLogoutFrameWithEveryOptionalNull() throws {
        let state = try decode(BlindOrderActivityAttributes.ContentState.self, """
        {"phase":"cancelled","plannedStart":null,"confirmDeadline":null,"placeName":null,
         "volunteerTopColor":null,"distanceMeters":null,"departureDistanceMeters":null}
        """)
        XCTAssertEqual(state.phase, .cancelled)
        XCTAssertNil(state.plannedStart)
        XCTAssertNil(state.placeName)
    }

    /// 后端第一段帧（`volunteerBaseState` + `deadline`）。
    func testDecodesTheBackendGuideIntroCallFrame() throws {
        let state = try decode(GuideRunAttributes.ContentState.self, """
        {"phase":"introCall","etaMinutes":null,"arriveAt":null,"progress":0.1,
         "runnerNearMeetingPoint":false,"distanceBucket":null,"deadline":817800000}
        """)
        XCTAssertEqual(state.phase, .introCall)
        XCTAssertEqual(state.deadline, Date(timeIntervalSinceReferenceDate: 817_800_000))
        XCTAssertNil(state.leaveBy)
    }

    /// 后端 V4 帧：`leaveBy` / `travelMinutes`。Gson 不写 null，键可能整个缺省。
    func testDecodesTheBackendGuidePreStartFrame() throws {
        let state = try decode(GuideRunAttributes.ContentState.self, """
        {"phase":"preStart","progress":0.1,"runnerNearMeetingPoint":false,"leaveBy":817857600,"travelMinutes":18}
        """)
        XCTAssertEqual(state.phase, .preStart)
        XCTAssertEqual(state.leaveBy, Date(timeIntervalSinceReferenceDate: 817_857_600))
        XCTAssertEqual(state.travelMinutes, 18)
        XCTAssertNil(state.deadline)
    }

    func testDecodesTheBackendGuideFirstStageEndFrame() throws {
        let state = try decode(GuideRunAttributes.ContentState.self, """
        {"phase":"scheduled","progress":0.1,"runnerNearMeetingPoint":false}
        """)
        XCTAssertEqual(state.phase, .scheduled)
    }

    /// 远程起卡的 `attributes`（后端 `LiveActivityService` 的两份 map）。
    func testDecodesTheRemoteStartAttributesForBothCards() throws {
        let blind = try decode(BlindOrderActivityAttributes.self, #"{"orderID":11,"startedAt":817857000}"#)
        XCTAssertEqual(blind.orderID, 11)
        XCTAssertEqual(blind.startedAt, Date(timeIntervalSinceReferenceDate: 817_857_000))

        let guide = try decode(GuideRunAttributes.self, #"{"orderID":11,"meetingPointName":"","plannedStart":817858800}"#)
        XCTAssertEqual(guide.orderID, 11)
        XCTAssertEqual(guide.meetingPointName, "")
        XCTAssertNil(guide.runnerSurname, "后端不传名字")
        XCTAssertEqual(guide.plannedStart, Date(timeIntervalSinceReferenceDate: 817_858_800))
    }

    // MARK: - 本地更新与推送不打架

    func testLocalUpdateCannotMoveAPushDrivenCardBackwards() {
        // 后端已推到「请确认见面安排」，首页手上还是几秒前「商量中」的订单。
        XCTAssertFalse(LiveActivityLocalUpdatePolicy.allows(
            currentRank: BlindOrderActivityPhase.confirmPlan.flowRank,
            proposedRank: BlindOrderActivityPhase.talking.flowRank,
            pushDriven: true
        ))
        XCTAssertFalse(LiveActivityLocalUpdatePolicy.allows(
            currentRank: GuideRunAttributes.Phase.departed.flowRank,
            proposedRank: GuideRunAttributes.Phase.preStart.flowRank,
            pushDriven: true
        ))
    }

    func testLocalUpdateMayMoveForwardOrStayOnTheSameScreen() {
        XCTAssertTrue(LiveActivityLocalUpdatePolicy.allows(
            currentRank: BlindOrderActivityPhase.enRoute.flowRank,
            proposedRank: BlindOrderActivityPhase.arrived.flowRank,
            pushDriven: true
        ))
        XCTAssertTrue(LiveActivityLocalUpdatePolicy.allows(
            currentRank: GuideRunAttributes.Phase.departed.flowRank,
            proposedRank: GuideRunAttributes.Phase.late.flowRank,
            pushDriven: true
        ), "准时 / 快迟到是同一屏")
    }

    func testWithoutPushTheLocalSideStaysInCharge() {
        // 重新匹配：没有推送时只有本地能把卡改回「正在找陪跑员」。
        XCTAssertTrue(LiveActivityLocalUpdatePolicy.allows(
            currentRank: BlindOrderActivityPhase.confirmPlan.flowRank,
            proposedRank: BlindOrderActivityPhase.matching.flowRank,
            pushDriven: false
        ))
    }

    func testClosingScreensAreNeverBlocked() {
        XCTAssertTrue(LiveActivityLocalUpdatePolicy.allows(
            currentRank: BlindOrderActivityPhase.arrived.flowRank,
            proposedRank: BlindOrderActivityPhase.cancelled.flowRank,
            pushDriven: true
        ))
    }

    // MARK: - 请求

    func testTokenEndpointsMatchTheBackendContract() {
        XCTAssertEqual(OrderEndpoint.blindLiveActivityToken.request.path, "/api/devices/blind-live-activity-token")
        XCTAssertEqual(OrderEndpoint.blindLiveActivityToken.request.method, .post)
        XCTAssertEqual(AuthEndpoint.liveActivityStartToken.request.path, "/api/devices/live-activity-start-token")
        XCTAssertEqual(AuthEndpoint.liveActivityStartToken.request.method, .post)
    }

    func testStartTokenRequestUsesTheContractKeys() throws {
        let body = try JSONEncoder().encode(LiveActivityStartTokenRequest(deviceToken: "dev01", pushToStartToken: "ab01"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(json, ["deviceToken": "dev01", "pushToStartToken": "ab01"])
    }

    func testHexIsLowercase() {
        XCTAssertEqual(LiveActivityTokenHex.string(Data([0x00, 0x0F, 0xA0, 0xFF])), "000fa0ff")
    }
}

/// 盲人卡的 token 端点与陪跑员那条走同一套替身（结果与调用记录共用），放这里免得撑大 `FakeOrderService`。
extension FakeOrderService {
    func registerBlindLiveActivityToken(_ hexToken: String, orderId: Int64) async throws {
        try await registerLiveActivityToken(hexToken, orderId: orderId)
    }
}
