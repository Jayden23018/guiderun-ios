import XCTest
@testable import blindRun

/// #1035：取消原因按角色分、陪跑员离开结果的解码与文案。
final class CancelReasonAndDepartureTests: XCTestCase {

    // MARK: 取消原因

    func testBlindRunnerSeesOnlyBlindReasonsInContractOrder() {
        XCTAssertEqual(
            CancelReasonCopy.reasons(forBlindRunner: true).map(\.rawValue),
            ["BLIND_PLAN_CHANGED", "BLIND_UNWELL", "BLIND_WEATHER", "BLIND_ARRANGED_ELSEWHERE", "BLIND_OTHER"]
        )
    }

    func testVolunteerSeesOnlyVolunteerReasons() {
        XCTAssertEqual(
            CancelReasonCopy.reasons(forBlindRunner: false).map(\.displayName),
            ["时间冲突了", "身体不舒服", "天气不合适", "路上耽搁，赶不过去", "其他"]
        )
    }

    func testReasonStepNeverClaimsDelivery() {
        let text = CancelReasonCopy.explanation(counterpart: "陪跑员")
        XCTAssertTrue(text.contains("会带上"))
        XCTAssertFalse(text.contains("已告诉"))
        XCTAssertFalse(text.contains("已通知"))
    }

    func testBlindSheetKeepsMatchingMessageOnlyWhileMatching() {
        XCTAssertNotNil(BlindCancelSheetCopy.message(for: .pendingMatch))
        XCTAssertEqual(BlindCancelSheetCopy.message(for: .driverArrived), BlindArrivalCancelCopy.confirmationMessage)
        XCTAssertNil(BlindCancelSheetCopy.message(for: .scheduledConfirmed))
    }

    func testCancelWithoutReasonSendsNoBody() async throws {
        let transport = RecordingTransport()
        transport.nextResponse = CancelOrderResponse(success: true, countedAsLateCancel: false)
        _ = try await OrderService(transport: transport).cancel(orderId: 7, reason: nil)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertNil(transport.requests.first?.body)
    }

    // MARK: 离开记录

    func testDeparturesRequestCarriesPageAndSize() async throws {
        let transport = RecordingTransport()
        transport.nextResponse = PageVolunteerDepartureResponse(content: [], last: true)
        _ = try await OrderService(transport: transport).departures(page: 2, size: 10)
        XCTAssertEqual(transport.requests.first?.query, ["page": "2", "size": "10"])
    }

    func testUnknownReasonAndStatusDecodeWithoutFailing() throws {
        let json = Data("""
        {"orderId":5,"reason":"SOMETHING_NEW","statusAtDeparture":"NEW_STATE",
         "departedAt":"2026-12-03T07:20:00","orderClosed":false,"plannedStartTime":null}
        """.utf8)
        let departure = try JSONDecoder().decode(VolunteerDepartureResponse.self, from: json)
        XCTAssertEqual(departure.reason, .unknown)
        XCTAssertEqual(departure.statusAtDeparture, .unknown)

        let presentation = VolunteerDeparturePresentation.make(departure)
        XCTAssertEqual(presentation.title, "你已不是这一单的陪跑员")
        XCTAssertEqual(presentation.orderLine, "这一单")
        XCTAssertNil(presentation.timeline, "认不出当时的状态时不画竖线")
    }

    func testStalledDepartureStopsAtTheBookedStepAndSaysTheOrderMovedOn() throws {
        let json = Data("""
        {"orderId":5,"reason":"DEPARTURE_STALLED","statusAtDeparture":"PENDING_ACCEPT",
         "departedAt":"2026-12-03T07:20:00","orderClosed":false,"plannedStartTime":"2026-12-03T07:00:00"}
        """.utf8)
        let presentation = VolunteerDeparturePresentation.make(
            try JSONDecoder().decode(VolunteerDepartureResponse.self, from: json)
        )
        XCTAssertEqual(presentation.title, "过了开跑时间还没出发")
        XCTAssertEqual(presentation.stoppedStep, .awaitDeparture)
        XCTAssertTrue(presentation.orderLine.hasSuffix("7:00 的陪跑"), presentation.orderLine)
        XCTAssertEqual(presentation.outcome, VolunteerDepartureCopy.outcome(orderClosed: false))
    }

    func testClosedOrderSaysItWasCancelledNotHandedOver() {
        XCTAssertEqual(VolunteerDepartureCopy.outcome(orderClosed: true), "这一单已经结束，不用你再陪跑了。")
        XCTAssertFalse(VolunteerDepartureCopy.outcome(orderClosed: true).contains("取消"), "orderClosed 有两种成因，不说原因（后端 #1121）")
        XCTAssertFalse(VolunteerDepartureCopy.outcome(orderClosed: true).contains("重新找陪跑员"))
        XCTAssertEqual(VolunteerDepartureCopy.shortOutcome(orderClosed: true), "这一单已结束")
    }
}
