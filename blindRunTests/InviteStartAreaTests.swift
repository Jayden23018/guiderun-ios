import XCTest
@testable import blindRun

/// 后端 #1105（#901 F-14，负责人 2026-12-01 定）：接单前的派单邀请只给起点的大致区域。
/// 适用 WS `NEW_ORDER`、`GET /api/volunteer/pending-invites`、`GET /api/orders/available`。
/// `startLatitude` / `startLongitude` 恒为 `null`，`distanceKm` 是粗档位、待回复列表里可能是 `null`。
final class InviteStartAreaTests: XCTestCase {
    private func decode(_ json: String) throws -> WSNewOrder {
        try JSONDecoder().decode(WSNewOrder.self, from: Data(json.utf8))
    }

    func testNewOrderDecodesStartAreaAndToleratesNullCoordinates() throws {
        let order = try decode("""
        {"type":"NEW_ORDER","orderId":7,"startAddress":"南山区粤海街道","startArea":"南山区粤海街道",
         "startLatitude":null,"startLongitude":null,"distanceKm":1.0,"plannedStart":"2026-12-06T07:30:00"}
        """)

        XCTAssertEqual(order.startArea, "南山区粤海街道")
        XCTAssertNil(order.startLatitude)
        XCTAssertNil(order.startLongitude)
        XCTAssertEqual(order.distanceKm, 1.0)
        XCTAssertEqual(order.inviteStartPlace, "南山区粤海街道")
    }

    /// 待回复列表的一项：没有 `type`，`distanceKm` 可以是 `null`，坐标键在但是 `null`。
    func testPendingInviteItemWithNullDistanceDecodes() throws {
        let data = Data("""
        {"consecutiveDeclineCount":0,"invites":[{"orderId":8,"startAddress":"福田区梅林街道","startArea":"福田区梅林街道",
         "startLatitude":null,"startLongitude":null,"distanceKm":null,"sentAt":"2026-12-05T10:00:00"}]}
        """.utf8)

        let response = try JSONDecoder().decode(PendingInvitesResponse.self, from: data)
        let item = try XCTUnwrap(response.invites?.first)

        XCTAssertNil(item.distanceKm)
        XCTAssertEqual(item.inviteStartPlace, "福田区梅林街道")
    }

    /// 区域没算出来：`startArea` 是 `null`，`startAddress` 是固定文字。这一行要藏起来，不能把固定文字当地点显示。
    func testStartAreaNullHidesTheRowEvenThoughStartAddressHasPlaceholder() throws {
        let order = try decode("""
        {"orderId":9,"startAddress":"具体地点接单后可见","startArea":null,"startLatitude":null,"startLongitude":null,"distanceKm":0.5}
        """)

        XCTAssertNil(order.inviteStartPlace)
    }

    func testBlankStartAreaAlsoHidesTheRow() throws {
        let order = try decode(#"{"orderId":9,"startAddress":"具体地点接单后可见","startArea":"  "}"#)

        XCTAssertNil(order.inviteStartPlace)
    }

    /// 旧后端（#1105 还没上线）：没有 `startArea` 键，`startAddress` 是精确地址，行为同改前。
    func testOldServerWithoutStartAreaKeyKeepsShowingStartAddress() throws {
        let order = try decode(#"{"orderId":10,"startAddress":"深圳湾公园 3 号入口","startLatitude":22.5,"startLongitude":113.9}"#)

        XCTAssertNil(order.startArea)
        XCTAssertEqual(order.inviteStartPlace, "深圳湾公园 3 号入口")
    }

    /// 新字段优先：两个都在时读 `startArea`。
    func testStartAreaWinsOverStartAddress() throws {
        let order = try decode(#"{"orderId":11,"startAddress":"别的文字","startArea":"南山区粤海街道"}"#)

        XCTAssertEqual(order.inviteStartPlace, "南山区粤海街道")
    }

    /// 邀请详情页副标题：区域 + 粗档位距离；区域没算出来时只剩距离，不出现固定文字。
    func testInviteSubtitleUsesAreaAndCoarseDistance() throws {
        let withArea = try decode(#"{"orderId":12,"startAddress":"南山区粤海街道","startArea":"南山区粤海街道","distanceKm":0.5}"#)
        let withoutArea = try decode(#"{"orderId":13,"startAddress":"具体地点接单后可见","startArea":null,"distanceKm":0.5}"#)

        let subtitleWith = VolunteerOrderFlowPresentation.make(dispatch: withArea, remainingSeconds: 60).subtitle
        let subtitleWithout = VolunteerOrderFlowPresentation.make(dispatch: withoutArea, remainingSeconds: 60).subtitle

        XCTAssertEqual(subtitleWith, "南山区粤海街道　离你约 0.5 公里")
        XCTAssertEqual(subtitleWithout, "离你约 0.5 公里")
        XCTAssertFalse(subtitleWithout.contains("接单后可见"))
    }

    /// 后端在 WS 拿不到陪跑员位置时 `distanceKm` 给 `0`：那是「不知道」，邀请卡不能显示「离你 0 公里」。
    func testZeroDistanceMeansUnknownAndShowsNoDistanceTile() throws {
        let unknown = try decode(#"{"orderId":11,"startArea":"南山区粤海街道","distanceKm":0}"#)
        let known = try decode(#"{"orderId":12,"startArea":"南山区粤海街道","distanceKm":0.5}"#)

        let unknownLabels = VolunteerOrderMetric.invite(unknown).map(\.label)
        let knownLabels = VolunteerOrderMetric.invite(known).map(\.label)

        XCTAssertFalse(unknownLabels.contains("离你"), "distanceKm 为 0 时不该画「离你」一格")
        XCTAssertTrue(knownLabels.contains("离你"), "0.5 公里是真实档位，要显示")
    }
}
