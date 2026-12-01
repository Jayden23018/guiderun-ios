import XCTest
@testable import blindRun

/// 举报入口改用「这一单上能举报的人」（backend#1088，后端 #915）。
@MainActor
final class ReportableCounterpartsTests: XCTestCase {

    private static let orderId: Int64 = 1088

    // MARK: - 端点与解码

    /// 路径钉死；不认识的 `relation` 照样解出来（显示为「这一单上和你有过交集的人」），坏的那一项只跳过它自己。
    func testFetchesTheOrderPathAndDecodesUnknownRelationsLeniently() async throws {
        let json = #"""
        [{"userId":11,"nameMasked":"张*","relation":"LEFT_AFTER_ACCEPTING"},
         {"userId":12,"nameMasked":"陪跑员","relation":"FORMER_PARTNER"},
         {"nameMasked":"坏*","relation":"ORDER_VOLUNTEER"},
         {"userId":13,"nameMasked":"王*","relation":"ORDER_BLIND"}]
        """#
        let transport = RecordingTransport()
        transport.nextResponse = try JSONDecoder().decode(SkippingUndecodable<ReportableCounterpart>.self, from: Data(json.utf8))

        let list = try await SafetyService(transport: transport).reportableCounterparts(orderId: 7)

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.method, .get)
        XCTAssertEqual(request.path, "/api/orders/7/reportable-counterparts")
        XCTAssertEqual(list.map(\.userId), [11, 12, 13], "缺 userId 的那一项跳过，其余照常")
        XCTAssertEqual(list[0].relation, .leftAfterAccepting)
        XCTAssertEqual(list[1].relation, .unknown)
        XCTAssertEqual(list[1].displayText, "陪跑员，这一单上和你有过交集的人")
        XCTAssertEqual(list[2].relation, .orderBlind)
    }

    /// 选人那一行：屏上「张*，接单后离开」，读屏去掉星号。
    func testRowsReadMaskedNameAndRelation() {
        let left = ReportableCounterpart(userId: 11, nameMasked: "张*", relation: .leftAfterAccepting)
        XCTAssertEqual(left.displayText, "张*，接单后离开")
        XCTAssertEqual(ReportableCounterpartCopy.spoken(left), "张，接单后离开")
    }

    // MARK: - 一位直接进举报页，几位先选

    func testOneCounterpartGoesStraightToTheReportPage() async {
        let h = makeHarness(.success([volunteer(11, .orderVolunteer)]))

        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)

        XCTAssertTrue(h.model.isPresented)
        XCTAssertEqual(h.model.selected, CounterpartSafetyTarget(userId: 11, orderId: Self.orderId, messageId: nil, quotedText: nil))
        XCTAssertEqual(h.safety.calls, ["reportableCounterparts(orderId:)"], "点了才取，取一次")
    }

    func testSeveralCounterpartsWaitForAChoice() async {
        let h = makeHarness(.success([volunteer(11, .orderVolunteer), volunteer(12, .leftAfterAccepting)]))

        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)
        XCTAssertTrue(h.model.isPresented)
        XCTAssertNil(h.model.selected, "几位时不替用户选")

        h.model.choose(volunteer(12, .leftAfterAccepting))
        XCTAssertEqual(h.model.selected?.userId, 12)
        XCTAssertEqual(h.model.selected?.orderId, Self.orderId)
    }

    /// 选中之后照旧 `POST /api/reports`：`targetUserId` 是选中的人，`orderId` 是这一单。
    func testReportCarriesTheChosenUserAndThisOrder() async throws {
        let h = makeHarness(.success([volunteer(11, .orderVolunteer), volunteer(12, .leftAfterAccepting)]))
        h.safety.reportResult = .success(UserReportTicket(id: 5))
        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)
        h.model.choose(volunteer(12, .leftAfterAccepting))
        let target = try XCTUnwrap(h.model.selected)
        let report = UserReportViewModel()
        report.reason = .unsafeBehavior

        let sent = await report.submit(target: target, appState: h.appState)

        XCTAssertTrue(sent)
        XCTAssertEqual(h.safety.lastReport?.targetUserId, 12)
        XCTAssertEqual(h.safety.lastReport?.orderId, Self.orderId)
    }

    // MARK: - 入口显隐

    func testEntryHiddenWhenNobodyIsReportable() async {
        let h = makeHarness(.success([]))
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        XCTAssertFalse(h.model.showsEntry)
    }

    func testEntryHiddenWhenNotAParticipant() async {
        let h = makeHarness(.failure(APIError.serverError(ErrorResponse(code: "ORDER_PERMISSION_DENIED", message: "您无权查看此订单"))))
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        XCTAssertFalse(h.model.showsEntry)
        XCTAssertEqual(h.model.phase, .unavailable)

        let bare = makeHarness(.failure(APIError.unknown(statusCode: 403)))
        await bare.model.prefetch(orderId: Self.orderId, appState: bare.appState)
        XCTAssertFalse(bare.model.showsEntry, "错误体解不出时按 403 状态码认")
    }

    func testEntryShownWhenSomeoneIsReportable() async {
        let h = makeHarness(.success([volunteer(11, .orderVolunteer)]))
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        XCTAssertTrue(h.model.showsEntry)
    }

    /// 网络没取到：入口留着；点了之后弹层照样打开、念出原因，不是「点了没反应」。
    func testNetworkFailureKeepsTheEntryAndExplainsAfterTapping() async {
        let offline = APIError.networkError(URLError(.notConnectedToInternet))
        let h = makeHarness(.failure(offline))
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        XCTAssertTrue(h.model.showsEntry)

        h.speech.resetSpokenHistoryForTesting()
        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)

        let expected = "没拉到可以举报的人。" + offline.localizedMessage
        XCTAssertTrue(h.model.isPresented)
        XCTAssertEqual(h.model.phase, .failed(expected))
        XCTAssertEqual(h.speech.spokenHistoryForTesting, [expected])
    }

    /// 只有手机确实没网才叫人检查网络；服务器出问题（网关 502）说服务的事。
    func testFailureCopyOnlyBlamesTheNetworkWhenThePhoneIsOffline() {
        let serverDown = ReportableCounterpartCopy.failed(APIError.unknown(statusCode: 502))
        XCTAssertTrue(serverDown.hasPrefix("没拉到可以举报的人。"))
        XCTAssertFalse(serverDown.contains("检查网络"), serverDown)
        XCTAssertEqual(serverDown, "没拉到可以举报的人。" + APIError.serverUnavailableMessage)
    }

    /// 会话失效（401）：全局出口会转去登录页，这里不念「没拉到」、收起弹层。
    func testSessionEndIsNeitherSpokenNorLeftOpen() async {
        let h = makeHarness(.failure(APIError.unauthorized))
        h.speech.resetSpokenHistoryForTesting()

        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)

        XCTAssertTrue(h.speech.spokenHistoryForTesting.isEmpty, "\(h.speech.spokenHistoryForTesting)")
        XCTAssertFalse(h.model.isPresented)
        XCTAssertFalse(h.model.showsEntry)
    }

    func testEntryHiddenWhenTheOrderIsGone() async {
        let h = makeHarness(.failure(APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))))
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        XCTAssertEqual(h.model.phase, .unavailable)
        XCTAssertFalse(h.model.showsEntry)
    }

    // MARK: - 无效 id 不留死行

    /// 只有一位且 id 无效：当成没有人，念出来；不能停在一屏没声音的「现在没有可以举报的人」。
    func testOnlyAnInvalidIdIsTreatedAsNobodyAndSpoken() async {
        let h = makeHarness(.success([volunteer(0, .orderVolunteer)]))
        h.speech.resetSpokenHistoryForTesting()

        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)

        XCTAssertEqual(h.model.phase, .loaded([]))
        XCTAssertEqual(h.speech.spokenHistoryForTesting, [ReportableCounterpartCopy.none])
    }

    /// 几位里混着一个无效 id：那一行不列出来（点了也没有对象）；剩一位就直接进举报页。
    func testInvalidIdsAreDroppedFromThePicker() async {
        let h = makeHarness(.success([volunteer(0, .leftAfterAccepting), volunteer(12, .orderVolunteer)]))

        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)

        XCTAssertEqual(h.model.selected?.userId, 12)
    }

    // MARK: - 取数竞态

    /// 状态一变 `.task(id:)` 就取消旧预取：被取消不算失败，入口不能闪出来。
    func testCancelledPrefetchIsNotAFailure() async {
        let h = makeHarness(.success([volunteer(11, .orderVolunteer)]))
        h.safety.reportableCounterpartsDelayNanoseconds = 5_000_000_000
        let prefetch = Task { await h.model.prefetch(orderId: Self.orderId, appState: h.appState) }
        while h.safety.calls.isEmpty { await Task.yield() }

        prefetch.cancel()
        await prefetch.value

        if case .failed = h.model.phase { XCTFail("取消被当成了失败") }
        XCTAssertFalse(h.model.showsEntry)
    }

    /// 先发的那次后回来，不许盖掉后发、先回来的那次。
    func testAStaleResultDoesNotOverwriteANewerOne() async {
        let h = makeHarness(.success([volunteer(11, .orderVolunteer)]))
        h.safety.reportableCounterpartsDelayNanoseconds = 300_000_000
        let older = Task { await h.model.prefetch(orderId: Self.orderId, appState: h.appState) }
        while h.safety.calls.isEmpty { await Task.yield() }

        h.safety.reportableCounterpartsDelayNanoseconds = 0
        h.safety.reportableCounterpartsResult = .success([])
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        await older.value

        XCTAssertEqual(h.model.phase, .loaded([]))
        XCTAssertFalse(h.model.showsEntry)
    }

    // MARK: - Mock

    func testMockListsTheDepartedVolunteerForTheRunnerAndTheRunnerForTheDepartedVolunteer() throws {
        let mock = MockAPIClient()
        mock.orders = [.preview(orderId: Self.orderId, status: .rematching)]
        mock.volunteerDepartures = [VolunteerDepartureResponse(
            orderId: Self.orderId, reason: .volunteerCancelled, statusAtDeparture: .scheduledConfirmed,
            departedAt: "2026-12-01T08:00:00", orderClosed: false, plannedStartTime: nil
        )]

        mock.mockRole = .blind
        let forRunner = try mock.handleGetReportableCounterparts(orderId: Self.orderId)
        XCTAssertEqual(forRunner.map(\.relation), [.leftAfterAccepting])

        mock.mockRole = .volunteer
        let forVolunteer = try mock.handleGetReportableCounterparts(orderId: Self.orderId)
        XCTAssertEqual(forVolunteer.map(\.relation), [.orderBlind])

        mock.volunteerDepartures = []
        mock.orders = [.preview(orderId: Self.orderId, status: .pendingMatch)]
        XCTAssertThrowsError(try mock.handleGetReportableCounterparts(orderId: Self.orderId)) { error in
            XCTAssertEqual((error as? APIError)?.errorCode, .orderPermissionDenied, "没接过这一单的陪跑员 403")
        }
    }

    /// 走 `MockAPIClient.request` 整条路（路由 + 按请求类型转换），不是直接调 handler：
    /// `SafetyService` 取的是 `SkippingUndecodable`，Mock 回裸数组时这里会抛 `decodingError`。
    func testMockServesTheListThroughTheRealRequestPath() async throws {
        let mock = MockAPIClient()
        mock.mockRole = .blind
        var order = OrderDetailResponse.preview(orderId: Self.orderId, status: .pendingAccept, volunteerName: "陈*")
        order.counterpartUserId = 9005
        mock.orders = [order]

        let list = try await SafetyService(transport: mock).reportableCounterparts(orderId: Self.orderId)

        XCTAssertEqual(list, [ReportableCounterpart(userId: 9005, nameMasked: "陈*", relation: .orderVolunteer)])
    }

    /// 跑者那一侧：现任陪跑员和接单后离开的陪跑员都列出来；名字只留首字。陪跑员那一侧的跑者名同样掩码。
    func testMockListsCurrentAndDepartedVolunteersWithMaskedNames() throws {
        let mock = MockAPIClient()
        var order = OrderDetailResponse.preview(orderId: Self.orderId, status: .pendingAccept, volunteerName: "王小明", blindName: "李明")
        order.counterpartUserId = 9007
        mock.orders = [order]
        mock.volunteerDepartures = [VolunteerDepartureResponse(
            orderId: Self.orderId, reason: .volunteerCancelled, statusAtDeparture: .scheduledConfirmed,
            departedAt: "2026-12-01T08:00:00", orderClosed: false, plannedStartTime: nil
        )]

        mock.mockRole = .blind
        let forRunner = try mock.handleGetReportableCounterparts(orderId: Self.orderId)
        XCTAssertEqual(forRunner.map(\.relation), [.orderVolunteer, .leftAfterAccepting])
        XCTAssertEqual(forRunner.map(\.nameMasked), ["王*", MockAPIClient.mockOrderVolunteerName])

        mock.mockRole = .volunteer
        XCTAssertEqual(try mock.handleGetReportableCounterparts(orderId: Self.orderId).map(\.nameMasked), ["李*"])
    }

    // MARK: - Helpers

    private struct Harness {
        let appState: AppState
        let safety: FakeSafetyService
        let speech: SpeechService
        let model: ReportableCounterpartsModel
    }

    private func makeHarness(_ result: Result<[ReportableCounterpart], Error>) -> Harness {
        let safety = FakeSafetyService()
        safety.reportableCounterpartsResult = result
        return Harness(appState: AppState(safety: safety), safety: safety, speech: SpeechService(), model: ReportableCounterpartsModel())
    }

    private func volunteer(_ id: Int64, _ relation: ReportableCounterpartRelation) -> ReportableCounterpart {
        ReportableCounterpart(userId: id, nameMasked: "张*", relation: relation)
    }
}
