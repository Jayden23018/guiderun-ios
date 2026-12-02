//
//  SafetyService.swift
//  blindRun
//
//  领域 service 层的第四片：求助·通话磨合·轨迹。范例是 `AuthService.swift`。
//

import Foundation

// MARK: - Endpoints

/// 本片用到的端点，**接单前通话磨合那四条除外** —— 它们早就写成
/// `IntroCallEndpoint`（`Core/Models/IntroCallModels.swift`）且已被用例逐条钉住，
/// 这里直接用，不再抄一份。同一条路径有两个定义就一定会漂。
///
/// 与 `AuthEndpoint` 同一条硬规矩：**一个 case 一条完整字面量路径**，不许拼接 ——
/// `scripts/validate-spec-coverage.mjs` 只认字符串字面量。
enum SafetyEndpoint {
    case triggerEmergency
    case activeEmergency
    case cancelEmergency(eventId: Int64)
    case volunteerEmergencyResponse(eventId: Int64)
    /// 结束后的轨迹回放。**盲人与志愿者共用**，权限由后端按订单参与方判。
    case orderTrack(orderId: Int64)
    /// 「播报位置」。两端拿到的**都是盲人**的位置；恒返 200，降级走 `degraded`。
    case orderLocationAddress(orderId: Int64)
    /// 事后工单。**两端都能提**（契约逐字：「只让盲人提，等于让志愿者的问题永远没有出口」）。
    ///
    /// 🚨 它**不是**紧急求助入口，契约的 description 里专门写了这一句：
    /// 「现在有危险」走 `/api/emergency/*`，两条路的时效差着一个数量级。
    /// 所以任何引导文案都不许把人从求助引到这里。
    case supportTicket
    /// 我的工单（`listMine`，createdAt 倒序）。与提交是同一条路径、不同方法。
    case myTickets
    /// 通话磨合期「这一单到底是不是我的」的唯一判据，见 `SafetyServing.matchedOrder`。
    case orderDetail(orderId: Int64)
    /// 举报。同样不是紧急求助入口，两端都能调。
    case report
    /// 拉黑（不再匹配此人）。立即生效、幂等，对方不被告知。
    case blockUser(userId: Int64)
    /// 解除拉黑。幂等。
    case unblockUser(userId: Int64)
    case blockedUsers

    var request: EndpointRequest {
        switch self {
        case .triggerEmergency:
            return EndpointRequest(.post, "/api/emergency/trigger")
        case .activeEmergency:
            return EndpointRequest(.get, "/api/emergency/active")
        case .cancelEmergency(let eventId):
            return EndpointRequest(.put, "/api/emergency/\(eventId)/cancel")
        case .volunteerEmergencyResponse(let eventId):
            return EndpointRequest(.put, "/api/emergency/\(eventId)/volunteer-response")
        case .orderTrack(let orderId):
            return EndpointRequest(.get, "/api/orders/\(orderId)/track")
        case .orderLocationAddress(let orderId):
            return EndpointRequest(.get, "/api/orders/\(orderId)/location/address")
        case .orderDetail(let orderId):
            return EndpointRequest(.get, "/api/orders/\(orderId)")
        case .supportTicket:
            return EndpointRequest(.post, "/api/support/tickets")
        case .myTickets:
            return EndpointRequest(.get, "/api/support/tickets")
        case .report:
            return EndpointRequest(.post, "/api/reports")
        case .blockUser(let userId):
            return EndpointRequest(.post, "/api/users/\(userId)/block")
        case .unblockUser(let userId):
            return EndpointRequest(.delete, "/api/users/\(userId)/block")
        case .blockedUsers:
            return EndpointRequest(.get, "/api/users/blocked")
        }
    }
}

// MARK: - Protocol

/// 求助·通话磨合·轨迹片对外的全部能力。
///
/// 这三块凑在一片，是因为它们围着**同一件事**转：把一次陪跑里的人身安全走完 ——
/// 接单前的通话决定「跟谁跑」，进行中的求助决定「出事怎么办」，结束后的轨迹是这趟跑步
/// 唯一的客观记录。它们和订单状态机是正交的：**求助不是订单状态**（`AGENTS.md` §6），
/// 通话磨合期后端连订单详情都不给志愿者看。
///
/// 与 `AuthServing` 同两条规矩：**每个方法都必须有生产调用点**（迁移时的 8 个与迁移前的
/// 8 个 `apiClient.<verb>` 一一对应；`submitIntroCallPlan` 的调用点是陪跑员 V2「填写见面安排」，
/// `VolunteerIntroCallViewModel.submitPlan`）；错误一律 `throws` 抛出去，**这一层不吞** ——
/// 吞在这里的错误在 UI 上表现成「点了没反应」，而这一片的每一条失败都必须被盲人**听见**。
protocol SafetyServing: Sendable {
    // 求助（`POST /api/emergency/trigger` 只记事件，不动订单状态）
    func triggerEmergency(_ request: EmergencyTriggerRequest) async throws -> EmergencyTriggerResponse
    func activeEmergency() async throws -> EmergencyActiveEnvelope
    func cancelEmergencyByOwner(eventId: Int64) async throws -> EmergencyCancelResponse
    func acknowledgeEmergencyAsVolunteer(eventId: Int64) async throws -> VolunteerEmergencyAcknowledgement

    // 接单前通话磨合（志愿者侧；盲人侧三个调用点还在 `BlindOrderStatusView` 里直接打，随订单片迁）
    func introCall(orderId: Int64) async throws -> IntroCallView
    func submitIntroCallDecision(orderId: Int64, decision: IntroCallDecision) async throws
    func reportIntroCallUnreachable(orderId: Int64) async throws
    /// 陪跑员提交见面安排单（#755）。**提交本身就是他的「合适」**；返回服务端存下的这一版。
    /// 内容与最新一版相同的重复提交（弱网重发）后端不加版本号，原样返回那一版。
    func submitIntroCallPlan(orderId: Int64, plan: IntroCallPlanRequest) async throws -> IntroCallPlanView
    func matchedOrder(orderId: Int64) async throws -> OrderDetailResponse

    // 轨迹
    func orderTrack(orderId: Int64) async throws -> OrderTrackResponse

    // 播报位置（盲人的位置，两端都能调）
    func orderLocationAddress(orderId: Int64) async throws -> OrderLocationAddressResponse

    // 事后工单
    func submitSupportTicket(_ request: SupportTicketRequest) async throws
    /// 我自己提交过的工单，最近的在前。一项解码失败只跳过那一项。
    func myTickets() async throws -> [SupportTicketSummary]

    // 举报与拉黑（backend#880）
    func report(_ request: UserReportRequest) async throws -> UserReportTicket
    /// 这一单上能举报的人（backend#1088）。空数组 = 现在没有可举报的人；不是当事人时抛 403。
    func reportableCounterparts(orderId: Int64) async throws -> [ReportableCounterpart]
    func blockUser(userId: Int64) async throws
    func unblockUser(userId: Int64) async throws
    func blockedUsers() async throws -> [BlockedUserResponse]
}

// MARK: - Implementation

/// 唯一的生产实现。**只做两件事**：选端点、转参数。判定属于调用方。
struct SafetyService: SafetyServing {
    let transport: any APIClientProtocol

    init(transport: any APIClientProtocol) {
        self.transport = transport
    }

    func triggerEmergency(_ request: EmergencyTriggerRequest) async throws -> EmergencyTriggerResponse {
        try await transport.send(SafetyEndpoint.triggerEmergency.request, body: request)
    }

    func activeEmergency() async throws -> EmergencyActiveEnvelope {
        try await transport.send(SafetyEndpoint.activeEmergency.request)
    }

    func cancelEmergencyByOwner(eventId: Int64) async throws -> EmergencyCancelResponse {
        try await transport.send(SafetyEndpoint.cancelEmergency(eventId: eventId).request)
    }

    /// 🚨 `action` **刻意不是参数**：志愿者端只有 `NEED_HELP` 这一个动作。
    /// 后端对 `FALSE_ALARM` 一律回 403 `EMERGENCY_VOLUNTEER_CANNOT_DISMISS` ——
    /// 一对一陪跑里志愿者可能就是威胁来源，撤销权只在受助者本人和客服手里（`AGENTS.md` §6）。
    /// 开成参数等于把这条红线交给每个调用点各记一遍。
    func acknowledgeEmergencyAsVolunteer(eventId: Int64) async throws -> VolunteerEmergencyAcknowledgement {
        try await transport.send(
            SafetyEndpoint.volunteerEmergencyResponse(eventId: eventId).request,
            query: ["action": "NEED_HELP"]
        )
    }

    func introCall(orderId: Int64) async throws -> IntroCallView {
        try await transport.send(IntroCallEndpoint.view.request(orderId: orderId))
    }

    func submitIntroCallDecision(orderId: Int64, decision: IntroCallDecision) async throws {
        let _: EmptyResponse = try await transport.send(
            IntroCallEndpoint.decision.request(orderId: orderId),
            body: IntroCallDecisionRequest(decision: decision)
        )
    }

    func reportIntroCallUnreachable(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            IntroCallEndpoint.unreachable.request(orderId: orderId)
        )
    }

    func submitIntroCallPlan(orderId: Int64, plan: IntroCallPlanRequest) async throws -> IntroCallPlanView {
        try await transport.send(IntroCallEndpoint.plan.request(orderId: orderId), body: plan)
    }

    /// `GET /api/orders/{id}`，但用途只有一个：**判本轮通话磨合成没成**。
    ///
    /// 成单时后端才写上 `order.volunteer`，而它正是 `getOrder` 的鉴权字段 ——
    /// 读得到 ⇒ 成了，仍然 403 ⇒ 这一单不是我的。通话端点刻意不回对方的表态，
    /// 这是该契约下唯一存在的判据（见 `VolunteerIntroCallViewModel.resolveFinishedRound`）。
    ///
    /// 订单片落地后这条会并进订单 service，这里删掉。
    func matchedOrder(orderId: Int64) async throws -> OrderDetailResponse {
        try await transport.send(SafetyEndpoint.orderDetail(orderId: orderId).request)
    }

    func orderTrack(orderId: Int64) async throws -> OrderTrackResponse {
        try await transport.send(SafetyEndpoint.orderTrack(orderId: orderId).request)
    }

    func orderLocationAddress(orderId: Int64) async throws -> OrderLocationAddressResponse {
        try await transport.send(SafetyEndpoint.orderLocationAddress(orderId: orderId).request)
    }

    /// 后端回 201 + 工单对象，提交这一步**一个字段都用不上** ⇒ 丢给 `EmptyResponse`。
    /// 要的只有「提交成没成」这一个事实；之后要看进度走 `myTickets`。
    func submitSupportTicket(_ request: SupportTicketRequest) async throws {
        let _: EmptyResponse = try await transport.send(
            SafetyEndpoint.supportTicket.request,
            body: request
        )
    }

    /// 只取第一页。`size` 取契约上限 100 的一半：一个人 24 小时最多提 5 条未关闭的，
    /// 50 条已经是很多个月的量，翻页是等到真有人翻不完再做的事。
    func myTickets() async throws -> [SupportTicketSummary] {
        let page: SupportTicketPage = try await transport.send(
            SafetyEndpoint.myTickets.request,
            query: ["page": "0", "size": "\(Self.myTicketsPageSize)"]
        )
        return page.content
    }

    static let myTicketsPageSize = 50

    func report(_ request: UserReportRequest) async throws -> UserReportTicket {
        try await transport.send(SafetyEndpoint.report.request, body: request)
    }

    /// 路径是订单族的，所以用 `OrderEndpoint`（与 `introCall` 用 `IntroCallEndpoint` 同理，不另抄一份）。
    /// 逐项宽容：一项形状不对只跳过那一项，其余的人照样能举报。
    func reportableCounterparts(orderId: Int64) async throws -> [ReportableCounterpart] {
        let list: SkippingUndecodable<ReportableCounterpart> = try await transport.send(
            OrderEndpoint.reportableCounterparts(orderId: orderId).request
        )
        return list.wrappedValue
    }

    func blockUser(userId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(SafetyEndpoint.blockUser(userId: userId).request)
    }

    func unblockUser(userId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(SafetyEndpoint.unblockUser(userId: userId).request)
    }

    /// 逐项宽容：一项形状不对只跳过那一项，不让用户失去解除其余人的入口。
    func blockedUsers() async throws -> [BlockedUserResponse] {
        let list: SkippingUndecodable<BlockedUserResponse> = try await transport.send(SafetyEndpoint.blockedUsers.request)
        return list.wrappedValue
    }
}
