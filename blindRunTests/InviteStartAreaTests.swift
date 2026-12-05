import XCTest
@testable import blindRun

/// 接单前派单邀请只给起点大致区域（后端 #901 F-14，backend#1106）。
/// 三处下发（WS `NEW_ORDER`、待回复列表）用同一个 `WSNewOrder`，所以只测这个类型和读它的展示层。
final class InviteStartAreaTests: XCTestCase {

    private static func decode(_ json: String) throws -> WSNewOrder {
        try JSONDecoder().decode(WSNewOrder.self, from: Data(json.utf8))
    }

    /// 后端接单前的真实形状：坐标键在、值是 null，`startAddress` 与 `startArea` 相同。
    private static let areaPush = """
    {"type":"NEW_ORDER","orderId":7,"startAddress":"南山区粤海街道","startArea":"南山区粤海街道",
     "startLatitude":null,"startLongitude":null,"distanceKm":1.5,
     "plannedStart":"2026-12-06T07:00:00","dispatchTimeoutSeconds":900,"requiresIntroCall":true}
    """

    func testNullCoordinatesDecodeAndAreaIsShown() throws {
        let order = try Self.decode(Self.areaPush)
        XCTAssertNil(order.startLatitude)
        XCTAssertNil(order.startLongitude)
        XCTAssertEqual(order.startAreaText, "南山区粤海街道")
    }

    /// 没算出来：`startArea` 是 null，`startAddress` 是固定占位文字。这一行必须隐藏，不能把占位文字当地点。
    func testNullAreaHidesTheRowInsteadOfFallingBackToStartAddress() throws {
        let json = Self.areaPush
            .replacingOccurrences(of: "\"startAddress\":\"南山区粤海街道\"", with: "\"startAddress\":\"具体地点接单后可见\"")
            .replacingOccurrences(of: "\"startArea\":\"南山区粤海街道\"", with: "\"startArea\":null")
        let order = try Self.decode(json)
        XCTAssertNil(order.startAreaText)
        let presentation = VolunteerOrderFlowPresentation.make(dispatch: order, remainingSeconds: 600)
        XCTAssertFalse(presentation.subtitle.contains("具体地点"), "占位文字不是地点：\(presentation.subtitle)")
    }

    func testMissingOrBlankAreaKeyAlsoHidesTheRow() throws {
        XCTAssertNil(try Self.decode(#"{"orderId":7}"#).startAreaText)
        XCTAssertNil(try Self.decode(#"{"orderId":7,"startArea":"  "}"#).startAreaText)
    }

    func testInviteSubtitleShowsAreaAndCoarseDistance() throws {
        let presentation = VolunteerOrderFlowPresentation.make(dispatch: try Self.decode(Self.areaPush), remainingSeconds: 600)
        XCTAssertTrue(presentation.subtitle.contains("南山区粤海街道"), presentation.subtitle)
        XCTAssertTrue(presentation.subtitle.contains("1.5"), presentation.subtitle)
    }

    /// WS 位置未知给 0，待回复列表给 null：都不是「0 公里」，都不显示。真实值最小 0.5。
    func testDistanceZeroAndNullAreUnknownNotZeroKilometres() throws {
        let zero = try Self.decode(Self.areaPush.replacingOccurrences(of: "\"distanceKm\":1.5", with: "\"distanceKm\":0"))
        let null = try Self.decode(Self.areaPush.replacingOccurrences(of: "\"distanceKm\":1.5", with: "\"distanceKm\":null"))
        let missing = try Self.decode(#"{"orderId":7}"#)
        for order in [zero, null, missing] {
            XCTAssertNil(order.distanceToStartKm)
            XCTAssertFalse(
                VolunteerOrderFlowPresentation.make(dispatch: order, remainingSeconds: 600).subtitle.contains("公里"),
                "距离不知道时不能写公里"
            )
            XCTAssertFalse(VolunteerOrderMetric.invite(order).contains { $0.label == "离你" })
        }
    }

    func testCoarseDistanceBucketIsShownAsIs() throws {
        let order = try Self.decode(Self.areaPush.replacingOccurrences(of: "\"distanceKm\":1.5", with: "\"distanceKm\":0.5"))
        XCTAssertEqual(order.distanceToStartKm, 0.5)
        XCTAssertEqual(VolunteerOrderMetric.invite(order).first { $0.label == "离你" }?.value, "0.5")
    }

    /// 待回复列表的一项：没有 `type`，距离 null，坐标 null，区域有值。整个列表必须解得出来。
    func testPendingInviteListItemWithNullCoordinatesAndDistanceDecodes() throws {
        let json = #"""
        {"consecutiveDeclineCount":0,"invites":[
          {"orderId":7,"inviteId":901,"sentAt":"2026-12-05T10:00:00","expiresAt":"2026-12-05T10:15:00",
           "dispatchTimeoutSeconds":900,"startAddress":"东莞市南城街道","startArea":"东莞市南城街道",
           "startLatitude":null,"startLongitude":null,"distanceKm":null,"requiresIntroCall":true}
        ]}
        """#
        let response = try APIPayloadDecoder.decodePayload(PendingInvitesResponse.self, from: Data(json.utf8), decoder: JSONDecoder())
        let invite = try XCTUnwrap(response.invites?.first)
        XCTAssertEqual(invite.startAreaText, "东莞市南城街道")
        XCTAssertNil(invite.distanceToStartKm)
    }
}
