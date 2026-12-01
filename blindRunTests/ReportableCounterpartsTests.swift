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
        let h = makeHarness(.failure(APIError.networkError(URLError(.notConnectedToInternet))))
        await h.model.prefetch(orderId: Self.orderId, appState: h.appState)
        XCTAssertTrue(h.model.showsEntry)

        h.speech.resetSpokenHistoryForTesting()
        await h.model.open(orderId: Self.orderId, appState: h.appState, speech: h.speech)

        XCTAssertTrue(h.model.isPresented)
        XCTAssertEqual(h.model.phase, .failed)
        XCTAssertEqual(h.speech.spokenHistoryForTesting, [ReportableCounterpartCopy.failed])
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
