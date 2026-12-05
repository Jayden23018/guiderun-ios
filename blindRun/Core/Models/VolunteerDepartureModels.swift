import Foundation

/// 陪跑员为什么离开了一单（`VolunteerDepartureResponse.reason`，后端 #1045）。
///
/// **开放枚举**：后端以后加值时落到 `.unknown`，页面退回中性的一句，不整条解码失败（`AGENTS.md` 枚举规则）。
nonisolated enum VolunteerDepartureReason: String, Decodable, Sendable {
    case volunteerCancelled = "VOLUNTEER_CANCELLED"
    case departureNotConfirmed = "DEPARTURE_NOT_CONFIRMED"
    case departureStalled = "DEPARTURE_STALLED"
    case signalLost = "SIGNAL_LOST"
    case notArrivedInTime = "NOT_ARRIVED_IN_TIME"
    case accountSuspended = "ACCOUNT_SUSPENDED"
    case unknown

    init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        self = VolunteerDepartureReason(rawValue: rawValue) ?? .unknown
    }
}

/// `GET /api/orders/{id}/departure` 与列表里的一行：陪跑员离开那一刻的快照。
/// 订单之后怎样（换了谁、完成没有）不在里面，也读不到。
nonisolated struct VolunteerDepartureResponse: Decodable, Sendable, Identifiable, Equatable {
    let orderId: Int64
    let reason: VolunteerDepartureReason
    /// 离开那一刻订单走到的状态，不是现在的状态。认不出的值落到 `.unknown`。
    let statusAtDeparture: RunOrderStatus
    let departedAt: String
    /// `true` = 他离开的同一刻订单也结束了（重派次数用完，或不够一轮通话转为没找到陪跑员；界面不说原因，后端 #1121）；`false` = 转去重新找人，之后的结果不告诉他。
    let orderClosed: Bool
    /// 离开那一刻的计划开跑时间快照，可能为空。
    let plannedStartTime: String?

    /// 同一单可能离开两次（先取消、接回、再离开），列表里用订单号 + 离开时刻区分。
    var id: String { "\(orderId)-\(departedAt)" }
}

/// `GET /api/orders/departures` 的分页信封。只解用得到的几项。
nonisolated struct PageVolunteerDepartureResponse: Decodable, Sendable {
    let content: [VolunteerDepartureResponse]
    let last: Bool?
}
