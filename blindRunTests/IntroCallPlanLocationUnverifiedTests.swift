import XCTest
@testable import blindRun

/// 见面安排单改集合点（backend#1092 / #756）：503 `INTRO_CALL_PLAN_LOCATION_UNVERIFIED`、
/// 地址以服务端返回为准、坐标没动就算没改地点。
@MainActor
final class IntroCallPlanLocationUnverifiedTests: XCTestCase {

    // MARK: - 固定场景：原约「明天 7:00–8:00，朝阳公园南门」

    private let southGate = (lat: 39.9300, lng: 116.4700)

    private var original: IntroCallOriginalArrangement {
        IntroCallOriginalArrangement(
            plannedStartTime: "2026-10-16T07:00:00".backendTimestamp,
            plannedEndTime: "2026-10-16T08:00:00".backendTimestamp,
            startAddress: "朝阳公园南门",
            startLatitude: southGate.lat,
            startLongitude: southGate.lng
        )
    }

    private var eastGate: VolunteerMeetupPlanDraft.Place {
        VolunteerMeetupPlanDraft.Place(address: "朝阳公园东门", latitude: southGate.lat + 0.0072, longitude: southGate.lng)
    }

    private func unverified() -> APIError {
        .serverError(ErrorResponse(code: "INTRO_CALL_PLAN_LOCATION_UNVERIFIED", message: "后端原文"))
    }

    // MARK: - 错误码与提示

    func testUnverifiedLocationCodeParsesAndReadsTheContractHint() {
        XCTAssertEqual(unverified().errorCode, .introCallPlanLocationUnverified)
        XCTAssertEqual(unverified().localizedMessage, "暂时核实不了新地点，可以先不改地点提交。")
    }

    /// 落在集合地点那一块，并且只有这个码给「不改地点，直接提交」—— 超距那条同在地点块，但不该给。
    func testUnverifiedLocationLandsUnderThePlaceAndOffersSubmittingWithoutIt() {
        let error = VolunteerMeetupPlanSubmitError.make(for: unverified(), distanceFromOriginal: 800)
        XCTAssertEqual(error.slot, .place)
        XCTAssertEqual(error.message, IntroCallMeetupCopy.planLocationUnverified)
        XCTAssertTrue(error.offersSubmitWithoutPlace)

        let tooFar = VolunteerMeetupPlanSubmitError.make(
            for: APIError.serverError(ErrorResponse(code: "INTRO_CALL_PLAN_TOO_FAR_FROM_ORIGINAL", message: "x")),
            distanceFromOriginal: 8400
        )
        XCTAssertEqual(tooFar.slot, .place)
        XCTAssertFalse(tooFar.offersSubmitWithoutPlace)
    }

    /// 被拒的这一次也计入每轮提交次数：只发一次、念一遍提示，不自动重试。
    func testUnverifiedLocationIsSpokenOnceAndNotRetriedAutomatically() async {
        let safety = FakeSafetyService()
        safety.introCallResult = .success(introCall())
        safety.submitIntroCallPlanResult = .failure(unverified())
        let h = makeHarness(safety)
        await h.viewModel.refresh()
        h.speech.resetSpokenHistoryForTesting()

        let outcome = await h.viewModel.submitPlan(IntroCallPlanRequest(place: .init(address: "朝阳公园东门", latitude: 39.9372, longitude: 116.47)), distanceFromOriginal: 800)

        guard case .failed(let error) = outcome else { return XCTFail("应当停在表单上：\(outcome)") }
        XCTAssertTrue(error.offersSubmitWithoutPlace)
        XCTAssertEqual(safety.calls.filter { $0 == "submitIntroCallPlan(orderId:plan:)" }.count, 1, "不许自动重试")
        XCTAssertEqual(h.speech.spokenHistoryForTesting, ["暂时核实不了新地点，可以先不改地点提交。"])
        XCTAssertEqual(h.viewModel.step, .awaitingCall)
    }

    /// 「不改地点，直接提交」按钮调的 `submitWithoutPlace`：只去掉集合点三项，时间、具体在哪儿见、两人上衣颜色照交。
    func testSubmittingWithoutPlaceDropsTheThreePlaceKeysAndKeepsTheRest() throws {
        var draft = filledDraft()
        XCTAssertNotNil(try body(draft.request())["startAddress"], "前提：第一次提交带着新集合点")

        let retry = try body(XCTUnwrap(draft.submitWithoutPlace(now: Self.now, windowEndsAt: nil, maxLeadDays: 30)))

        XCTAssertNil(draft.place, "表单上的集合点同时恢复成原约")
        for key in ["startAddress", "startLatitude", "startLongitude"] {
            XCTAssertNil(retry[key], "\(key) 不该再发")
        }
        XCTAssertEqual(retry["plannedStartTime"] as? String, "2026-10-16T07:30:00")
        XCTAssertEqual(retry["meetSpotNote"] as? String, "东门保安亭左侧")
        XCTAssertEqual(retry["volunteerTopColor"] as? String, "RED")
        XCTAssertEqual(retry["runnerTopColor"] as? String, "BLUE")
    }

    /// 别处的本地校验过不去时（这里是见面位置超 30 字）：不清地点、不给请求体，并给出按钮上要说的原因。
    /// 否则点一下地点没了、提交又被静默挡住，503 提示还挂着、按钮却消失了。
    func testSubmittingWithoutPlaceIsHeldBackByOtherLocalErrors() {
        var draft = filledDraft()
        draft.meetSpotNote = String(repeating: "门", count: 31)

        XCTAssertEqual(draft.blockerIgnoringPlace(now: Self.now, windowEndsAt: nil, maxLeadDays: 30), VolunteerMeetupPlanCopy.meetSpotTooLong)
        XCTAssertNil(draft.submitWithoutPlace(now: Self.now, windowEndsAt: nil, maxLeadDays: 30))
        XCTAssertEqual(draft.place, eastGate, "挡住时草稿不动")
    }

    // MARK: - 坐标没动就是没改地点

    /// 只换了地点名称、坐标与原约相同：后端当成没改，表单不许先说「已变更：集合地点」，也不把地点发上去。
    func testRenamingWithoutMovingIsNotAPlaceChange() {
        var draft = VolunteerMeetupPlanDraft(original: original)
        draft.place = VolunteerMeetupPlanDraft.Place(address: "南门保安亭", latitude: southGate.lat, longitude: southGate.lng)

        XCTAssertFalse(draft.placeChanged)
        XCTAssertNil(draft.submitButtonCaption)
        XCTAssertNil(draft.request().place)

        draft.place = VolunteerMeetupPlanDraft.Place(address: "朝阳公园南门", latitude: southGate.lat + 0.0045, longitude: southGate.lng)
        XCTAssertTrue(draft.placeChanged, "同名不同点仍算改")
    }

    /// 原约没有坐标时比不了：选了地点就算改（后端拿订单此刻的坐标比，缺坐标必然不同）。
    func testPickingAPlaceCountsAsAChangeWhenTheOriginalHasNoCoordinates() {
        let noCoordinates = IntroCallOriginalArrangement(
            plannedStartTime: original.plannedStartTime, plannedEndTime: original.plannedEndTime,
            startAddress: "朝阳公园南门", startLatitude: nil, startLongitude: nil
        )
        var draft = VolunteerMeetupPlanDraft(original: noCoordinates)
        draft.place = VolunteerMeetupPlanDraft.Place(address: "朝阳公园南门", latitude: southGate.lat, longitude: southGate.lng)

        XCTAssertTrue(draft.placeChanged, "同名也算：没有坐标就无从判断没挪")
        XCTAssertNotNil(draft.request().place)
    }

    // MARK: - 地址以服务端为准

    /// 提交成功后 V3 摘要与头卡用返回体里的地址，不回显陪跑员选的 POI 名称。
    func testAfterSubmittingTheSummaryShowsTheServerAddress() async throws {
        let safety = FakeSafetyService()
        safety.introCallResult = .success(introCall())
        safety.submitIntroCallPlanResult = .success(IntroCallPlanView(
            version: 1, startAddress: "北京市朝阳区朝阳公园南路1号", startLatitude: eastGate.latitude, startLongitude: eastGate.longitude
        ))
        let h = makeHarness(safety)
        await h.viewModel.refresh()
        var draft = VolunteerMeetupPlanDraft(original: original)
        draft.place = eastGate

        _ = await h.viewModel.submitPlan(draft.request(), distanceFromOriginal: draft.distanceFromOriginal)

        let view = try XCTUnwrap(h.viewModel.introCall)
        let plan = try XCTUnwrap(view.meetupPlan)
        let summary = VolunteerMeetupPlanSummary.make(plan: plan, original: view.originalArrangement)
        XCTAssertEqual(summary.address, "北京市朝阳区朝阳公园南路1号")
        let placeRow = try XCTUnwrap(summary.rows.first { $0.id == "place" })
        XCTAssertTrue(placeRow.accessibilityLabel.contains("北京市朝阳区朝阳公园南路1号"))
        XCTAssertFalse(placeRow.accessibilityLabel.contains("朝阳公园东门"), "本地选的名称不作数")
    }

    // MARK: - Mock 跟上

    /// 改了集合点：Mock 回一条和本地填写不同的地址；只换名称不动坐标：当成没改。
    func testMockResolvesTheAddressFromCoordinatesAndIgnoresRenames() throws {
        let mock = makeMock()
        let order = try XCTUnwrap(mock.orders.first)
        let lat = try XCTUnwrap(order.startLatitude), lng = try XCTUnwrap(order.startLongitude)

        let moved = try mock.handleSubmitIntroCallPlan(
            orderId: Self.orderId, body: IntroCallPlanRequest(place: .init(address: "陪跑员填的名字", latitude: lat + 0.0072, longitude: lng))
        )
        XCTAssertEqual(moved.startAddress, MockAPIClient.mockResolvedStartAddress)
        XCTAssertNotEqual(moved.startAddress, "陪跑员填的名字")

        let renamed = try mock.handleSubmitIntroCallPlan(
            orderId: Self.orderId, body: IntroCallPlanRequest(place: .init(address: "另一个名字", latitude: lat, longitude: lng))
        )
        XCTAssertNil(renamed.startAddress, "坐标与订单此刻的集合点相同 = 没改地点")
    }

    /// 打开开关后改地点 503 并计数；不带地点重交照常成功。
    func testMockRejectsAMovedPlaceWhenUnverifiedAndAcceptsTheResubmitWithoutIt() throws {
        let mock = makeMock()
        mock.introCallPlanLocationUnverified = true
        let order = try XCTUnwrap(mock.orders.first)
        let moved = IntroCallPlanRequest(
            place: .init(address: "东门", latitude: try XCTUnwrap(order.startLatitude) + 0.0072, longitude: try XCTUnwrap(order.startLongitude)),
            meetSpotNote: "东门保安亭左侧"
        )

        XCTAssertThrowsError(try mock.handleSubmitIntroCallPlan(orderId: Self.orderId, body: moved)) { error in
            XCTAssertEqual((error as? APIError)?.errorCode, .introCallPlanLocationUnverified)
        }
        XCTAssertEqual(mock.introCallPlanSubmissionCounts[Self.orderId], 1, "被拒的也算一次")

        let stored = try mock.handleSubmitIntroCallPlan(orderId: Self.orderId, body: IntroCallPlanRequest(meetSpotNote: "东门保安亭左侧"))
        XCTAssertEqual(stored.version, 1)
        XCTAssertNil(stored.startAddress)
        XCTAssertEqual(stored.meetSpotNote, "东门保安亭左侧")
    }

    // MARK: - Helpers

    private static let orderId: Int64 = 1092
    /// 原约（10 月 16 日 7:00）前一晚 8 点：改到 7:30 在提前量之内、不碰夜间窗口。
    private static let now = "2026-10-15T20:00:00".backendTimestamp!

    /// 503 之前那一版：改了时间与地点，填了见面位置和两人上衣。
    private func filledDraft() -> VolunteerMeetupPlanDraft {
        var draft = VolunteerMeetupPlanDraft(original: original)
        draft.plannedStart = "2026-10-16T07:30:00".backendTimestamp
        draft.place = eastGate
        draft.meetSpotNote = "东门保安亭左侧"
        draft.volunteerTopColor = .red
        draft.runnerTopColor = .blue
        return draft
    }

    private func makeMock() -> MockAPIClient {
        let mock = MockAPIClient()
        mock.orders = [.preview(orderId: Self.orderId, status: .pendingIntroCall)]
        mock.mockRole = .volunteer
        return mock
    }

    /// view model 对 `appState` 是 `weak`，三样都由用例自己持有。
    private struct Harness {
        let appState: AppState
        let speech: SpeechService
        let viewModel: VolunteerIntroCallViewModel
    }

    private func makeHarness(_ safety: FakeSafetyService) -> Harness {
        let appState = AppState(safety: safety)
        let speech = SpeechService()
        let viewModel = VolunteerIntroCallViewModel()
        viewModel.configure(orderId: Self.orderId, appState: appState, speechService: speech)
        return Harness(appState: appState, speech: speech, viewModel: viewModel)
    }

    private func introCall() -> IntroCallView {
        IntroCallView(
            counterpartName: "王*", counterpartPhone: nil, counterpartPhoneMasked: "138****0001", myDecision: nil,
            windowEndsAt: nil, startAddress: "朝阳公园南门",
            plannedStartTime: "2026-10-16T07:00:00", plannedEndTime: "2026-10-16T08:00:00",
            startLatitude: southGate.lat, startLongitude: southGate.lng, plan: nil
        )
    }

    private func body(_ request: IntroCallPlanRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
