//
//  OrderService.swift
//  blindRun
//
//  领域 service 层的第二片：订单。形状照 `AuthService.swift`。
//

import Foundation

// MARK: - Protocol

/// 订单片对外的全部能力。
///
/// **每个方法都必须有生产调用点**，没有的当场删 —— service 层的价值是收敛调用点，
/// 不是先摆一层空壳。当前 22 个方法覆盖迁移前 7 个 view 文件里的 49 个 `apiClient.<verb>`
/// （另外 2 个是 `/api/volunteer/profile` 与 `/api/volunteer/registration/status`，
/// 它们在 `AuthServing` 上已有方法，走那边而不是在这里开第二条同路径；
/// 还有 1 个是 `VoiceOrderEndpoint.parseOrder`，属语音片）。
///
/// 错误一律 `throws` 抛出去，**这一层不吞**。谁负责渲染谁 catch：
/// 吞在 service 里的错误在 UI 上表现成「点了没反应」，对盲人端就是事故。
///
/// 🚨 **这一层不做业务判定。** 「这个状态能不能取消」「陌生人该发 ACCEPT 还是 INTERESTED」
/// 全在调用方（`RunOrderStatus` 的那些穷举 switch、`VolunteerOrderActionGuard`）。
/// 在这里补一条判断，就多一处「Mock 和真实后端行为不一样」的来源。
protocol OrderServing: Sendable {
    // 下单与查询
    func createOrder(_ request: CreateOrderRequest) async throws -> OrderResponse
    func myOrders() async throws -> PagedOrderResponse
    /// 冷启动 / 重连时问服务端「这个盲人现在有没有一条没走完的单」。
    /// 没有时 `data` 为 `null`（不是 404、不是空对象），所以返回信封而不是订单本体。
    func activeOrder() async throws -> ActiveOrderEnvelope
    func orderDetail(orderId: Int64) async throws -> OrderDetailResponse
    /// 出发点（GCJ-02）附近有没有可接单的陪跑员。只用来提示，下单不看它。
    func nearbyVolunteers(latitude: Double, longitude: Double) async throws -> NearbyVolunteersResponse

    /// 附近可接订单摘要（裸数组）。**调用方只有邀请卡的补数逻辑**，
    /// 用途与「为什么正在等我回复的那一单也在里面」见 `AvailableOrderResponse`。
    ///
    /// 两种合法的空数组（都不是错误）：志愿者还没上报过位置、资质未通过审核。
    /// 两者都落在同一条降级上 —— 补不到就那一行不渲染。
    func availableOrders() async throws -> [AvailableOrderResponse]

    /// 待回复邀请的快照（后端 #366）。**列表是快照**：能不能接最终以 `/respond` 为准。
    func pendingInvites() async throws -> PendingInvitesResponse

    /// 志愿者手上**接下来要去的**那几单，按状态取一档。
    ///
    /// 🚩 **为什么不复用 `dispatchSummary()`**：后端 `VolunteerService.loadActiveOrders` 的白名单只有
    /// `IN_PROGRESS` / `DRIVER_EN_ROUTE` / `DRIVER_ARRIVED`。`SCHEDULED_CONFIRMED` 与
    /// `PENDING_ACCEPT` 都不在里面 ⇒ 这两态的单在首页与接单主页上**根本不存在**，
    /// 而它们各自带着一个有时限的动作（临期确认 60 分钟到期 / 该出发了）。
    /// 已请后端把 `PENDING_ACCEPT` 加进白名单（见 `demo/docs/handoff.md` 2026-09-18 那条），
    /// 落地后 `PENDING_ACCEPT` 这一次调用可以撤掉；在那之前自己打列表端点。
    ///
    /// 🔴 **一次只能问一个状态。** 后端 `OrderController.getMyOrders` 是
    /// `parseOrderStatus(status)` → `List.of(orderStatus)`，契约里 `status` 也是
    /// `type: string`（`api_spec.yaml:3265-3269`）—— 传 `"A,B"` 只会解析失败，
    /// 不要试图把两个状态拼进一个参数。要两档就调两次。
    func volunteerOrders(status: RunOrderStatus) async throws -> PagedOrderResponse

    // 状态流转
    /// 盲人端不需要响应体，所以 `@discardableResult`；陪跑员端读 `countedAsLateCancel`。
    @discardableResult
    func cancel(orderId: Int64, reason: OrderCancelReason?) async throws -> CancelOrderResponse
    func respond(orderId: Int64, action: OrderRespondAction) async throws
    func enRoute(orderId: Int64) async throws
    func arrived(orderId: Int64) async throws
    func startService(orderId: Int64) async throws
    /// 闸开着时第一次调用只记请求（`completed=false`），见 `FinishOrderResponse`。盲人端结束与 Mock 代打不读响应。
    @discardableResult
    func finish(orderId: Int64) async throws -> FinishOrderResponse
    /// 跑者确认已在安全的地方（后端 #902）。成功即订单完成。
    func confirmSafe(orderId: Int64) async throws

    /// 跨天预约单的临期确认。与 `enRoute` **不是一回事**，理由见 `OrderEndpoint.confirmDeparture`。
    func confirmDeparture(orderId: Int64) async throws

    // 陪跑员订单页 v2。两个催促动作返回 `delivered` —— `false` 要提示「对方可能没收到」。
    func sendQuickMessage(_ code: QuickMessageCode, orderId: Int64) async throws -> OrderNudgeResponse
    func ringRunner(orderId: Int64) async throws -> OrderNudgeResponse
    /// 跑者让陪跑员的手机响（后端 #1046）。响应与 `ringRunner` 同形，`ringingUntil` 之前按钮不可点。
    func ringVolunteer(orderId: Int64) async throws -> OrderNudgeResponse
    /// 等满时限后结束等待。订单转 `CANCELLED`，不算陪跑员取消。
    func endWaiting(orderId: Int64) async throws
    /// 上传陪跑员锁屏卡的推送 token（十六进制）。同一单再传一次即覆盖。
    func registerLiveActivityToken(_ hexToken: String, orderId: Int64) async throws
    /// 上传盲人「约跑进度」锁屏卡的推送 token（十六进制，backend#950）。同一单再传一次即覆盖。
    func registerBlindLiveActivityToken(_ hexToken: String, orderId: Int64) async throws

    // 跑步中（DECISIONS-v2 V15）。暂停/继续是陪跑员 token。节奏信号 2026-10-07 删除（方向 A）。
    func pauseRun(orderId: Int64) async throws
    func resumeRun(orderId: Int64) async throws
    /// 跑者给陪跑员留言。空串 = 清空。返回后端去掉首尾空白后的值，清空时为 `nil`。
    func updateRunnerMessage(_ text: String, orderId: Int64) async throws -> RunnerMessageResponse

    /// 延长等待窗口。**端点由调用方按状态选**（`RunOrderStatus.keepWaitingEndpoint`）——
    /// 两条端点的前置状态互斥，选错得到的 409 含义是「你手上的状态已经过期了」，
    /// 而不是「换一个 URL 再打一次」。这条判定留在调用方，这里只负责发出去。
    func keepWaiting(_ endpoint: KeepWaitingEndpoint, orderId: Int64) async throws

    // 评价与状态记录
    func submitReview(_ request: CreateReviewRequest, orderId: Int64) async throws
    func reviews(orderId: Int64) async throws -> OrderReviewEnvelope
    func statusLogs(orderId: Int64) async throws -> [OrderStatusLog]

    // 陪跑员离开过的单（后端 #1045）。订单详情对他是 403，这两条只给他离开那一刻的快照。
    func departure(orderId: Int64) async throws -> VolunteerDepartureResponse
    func departures(page: Int, size: Int) async throws -> PageVolunteerDepartureResponse

    // 接单前通话磨合（盲人侧。志愿者侧的 `unreachable` 还在 `VolunteerIntroCallView` 里直连）
    func introCallView(orderId: Int64) async throws -> IntroCallView
    func submitIntroCallDecision(_ decision: IntroCallDecision, orderId: Int64) async throws
    func notifyIntroCallIncoming(orderId: Int64) async throws
    /// 盲人确认见面安排单的第 `version` 版（#755）＝ 盲人的「合适」。新版客户端**一律**走这里，不判后端开关。
    ///
    /// 409 `INTRO_CALL_PLAN_STALE` 在这一层接住、返回 `.planChanged`（契约原话「它不是错误」）——
    /// 这是本层「不吞错误」的唯一例外，而且不算吞：结果照样交给调用方，只是换成它没法和失败混用的形状。
    /// 其余失败照旧抛出。生产调用点随 #434（盲人 B3 确认）落地。
    func confirmIntroCallPlan(orderId: Int64, version: Int) async throws -> IntroCallPlanConfirmation

    // 行程实时分享
    func startLiveShare(orderId: Int64) async throws -> ShareLinkResponse
    func stopLiveShare(orderId: Int64) async throws

    // 陪跑途中
    func volunteerLocation() async throws -> VolunteerLocationResponse

    // 志愿者派单
    func dispatchSummary() async throws -> VolunteerDispatchSummaryResponse
    func setDispatchStatus(wantsDispatch: Bool) async throws
}

// MARK: - Implementation

/// 唯一的生产实现。**只做两件事**：选端点、转参数。
///
/// 不做重试、不做缓存、不做错误分类 —— 那些属于调用方或 `APIClient`。
extension OrderServing {
    /// 不附原因的取消（全部现有调用点）。
    @discardableResult
    func cancel(orderId: Int64) async throws -> CancelOrderResponse {
        try await cancel(orderId: orderId, reason: nil)
    }
}

struct OrderService: OrderServing {
    let transport: any APIClientProtocol

    init(transport: any APIClientProtocol) {
        self.transport = transport
    }

    func createOrder(_ request: CreateOrderRequest) async throws -> OrderResponse {
        try await transport.send(OrderEndpoint.create.request, body: request)
    }

    /// 只取第一页，每页 `myOrdersPageSize` 条。后端按 `createdAt` 倒序，契约默认每页 10 条。
    ///
    /// ponytail: 「记录」底部「未完成的预约」只看这一页：已取消 / 暂无志愿者的单被挤到第二页就不列了。
    /// 真遇到再改成按 `status` 分别查。
    func myOrders() async throws -> PagedOrderResponse {
        try await transport.send(OrderEndpoint.mine.request, query: ["size": String(Self.myOrdersPageSize)])
    }

    static let myOrdersPageSize = 50

    func activeOrder() async throws -> ActiveOrderEnvelope {
        try await transport.send(OrderEndpoint.active.request)
    }

    func orderDetail(orderId: Int64) async throws -> OrderDetailResponse {
        try await transport.send(OrderEndpoint.detail(orderId: orderId).request)
    }

    func nearbyVolunteers(latitude: Double, longitude: Double) async throws -> NearbyVolunteersResponse {
        try await transport.send(
            OrderEndpoint.nearbyVolunteers.request,
            query: ["latitude": String(latitude), "longitude": String(longitude)]
        )
    }

    func availableOrders() async throws -> [AvailableOrderResponse] {
        try await transport.send(OrderEndpoint.available.request)
    }

    func pendingInvites() async throws -> PendingInvitesResponse {
        try await transport.send(OrderEndpoint.pendingInvites.request)
    }

    /// 🚨 **query 必须走 `send(_:query:)`，绝不能拼进路径字面量**，两个理由各自都足以致命：
    /// ① `APIClient.request` 用 `baseURL.appendingPathComponent(path)`，`?` 会被百分号编码成
    ///    `%3F` —— 打出去是一条 404，而客户端只看到「请求的资源不存在」，看不出是自己拼错了。
    /// ② `scripts/validate-spec-coverage.mjs` 扫的是引号里的整串且**不剥 query**，
    ///    `"/api/orders/mine?role=..."` 在契约里不存在 ⇒ 当场判硬错误。
    func volunteerOrders(status: RunOrderStatus) async throws -> PagedOrderResponse {
        try await transport.send(
            OrderEndpoint.mine.request,
            query: ["role": "VOLUNTEER", "status": status.rawValue]
        )
    }

    /// `reason` 为 `nil` 时不发请求体，与加预设原因（backend#1055）之前完全一样。
    @discardableResult
    func cancel(orderId: Int64, reason: OrderCancelReason?) async throws -> CancelOrderResponse {
        let request = OrderEndpoint.cancel(orderId: orderId).request
        guard let reason else { return try await transport.send(request) }
        return try await transport.send(request, body: CancelOrderRequest(reason: reason))
    }

    func respond(orderId: Int64, action: OrderRespondAction) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.respond(orderId: orderId).request,
            body: OrderRespondRequest(action: action)
        )
    }

    func enRoute(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.enRoute(orderId: orderId).request)
    }

    func arrived(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.arrived(orderId: orderId).request)
    }

    func startService(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.startService(orderId: orderId).request)
    }

    @discardableResult
    func finish(orderId: Int64) async throws -> FinishOrderResponse {
        try await transport.send(OrderEndpoint.finish(orderId: orderId).request)
    }

    func confirmSafe(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.confirmSafe(orderId: orderId).request)
    }

    func confirmDeparture(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.confirmDeparture(orderId: orderId).request
        )
    }

    func sendQuickMessage(_ code: QuickMessageCode, orderId: Int64) async throws -> OrderNudgeResponse {
        try await transport.send(
            OrderEndpoint.quickMessage(orderId: orderId).request,
            body: QuickMessageRequest(code: code)
        )
    }

    func ringRunner(orderId: Int64) async throws -> OrderNudgeResponse {
        try await transport.send(OrderEndpoint.ringRunner(orderId: orderId).request)
    }

    func ringVolunteer(orderId: Int64) async throws -> OrderNudgeResponse {
        try await transport.send(OrderEndpoint.ringVolunteer(orderId: orderId).request)
    }

    func registerLiveActivityToken(_ hexToken: String, orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.liveActivityToken.request,
            body: LiveActivityTokenRequest(orderId: orderId, pushToken: hexToken)
        )
    }

    func registerBlindLiveActivityToken(_ hexToken: String, orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.blindLiveActivityToken.request,
            body: LiveActivityTokenRequest(orderId: orderId, pushToken: hexToken)
        )
    }

    func pauseRun(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.pauseRun(orderId: orderId).request)
    }

    func resumeRun(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.resumeRun(orderId: orderId).request)
    }

    func endWaiting(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.endWaiting(orderId: orderId).request)
    }

    func updateRunnerMessage(_ text: String, orderId: Int64) async throws -> RunnerMessageResponse {
        try await transport.send(
            OrderEndpoint.runnerMessage(orderId: orderId).request,
            body: RunnerMessageRequest(text: text)
        )
    }

    func keepWaiting(_ endpoint: KeepWaitingEndpoint, orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.keepWaiting(endpoint, orderId: orderId).request
        )
    }

    func submitReview(_ request: CreateReviewRequest, orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.review(orderId: orderId).request,
            body: request
        )
    }

    func reviews(orderId: Int64) async throws -> OrderReviewEnvelope {
        try await transport.send(OrderEndpoint.reviews(orderId: orderId).request)
    }

    func statusLogs(orderId: Int64) async throws -> [OrderStatusLog] {
        try await transport.send(OrderEndpoint.statusLogs(orderId: orderId).request)
    }

    func departure(orderId: Int64) async throws -> VolunteerDepartureResponse {
        try await transport.send(OrderEndpoint.departure(orderId: orderId).request)
    }

    func departures(page: Int, size: Int) async throws -> PageVolunteerDepartureResponse {
        try await transport.send(
            OrderEndpoint.departures.request,
            query: ["page": String(page), "size": String(size)]
        )
    }

    func introCallView(orderId: Int64) async throws -> IntroCallView {
        try await transport.send(OrderEndpoint.introCall(.view, orderId: orderId).request)
    }

    func submitIntroCallDecision(_ decision: IntroCallDecision, orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.introCall(.decision, orderId: orderId).request,
            body: IntroCallDecisionRequest(decision: decision)
        )
    }

    func notifyIntroCallIncoming(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.introCall(.notifyIncoming, orderId: orderId).request
        )
    }

    func confirmIntroCallPlan(orderId: Int64, version: Int) async throws -> IntroCallPlanConfirmation {
        do {
            let _: EmptyResponse = try await transport.send(
                OrderEndpoint.introCall(.decision, orderId: orderId).request,
                body: IntroCallDecisionRequest(decision: .accept, planVersion: version)
            )
            return .confirmed
        } catch let error as APIError where error.errorCode == .introCallPlanStale {
            return .planChanged
        }
    }

    func startLiveShare(orderId: Int64) async throws -> ShareLinkResponse {
        try await transport.send(OrderEndpoint.startLiveShare(orderId: orderId).request)
    }

    func stopLiveShare(orderId: Int64) async throws {
        let _: EmptyResponse = try await transport.send(OrderEndpoint.stopLiveShare(orderId: orderId).request)
    }

    func volunteerLocation() async throws -> VolunteerLocationResponse {
        try await transport.send(OrderEndpoint.volunteerLocation.request)
    }

    func dispatchSummary() async throws -> VolunteerDispatchSummaryResponse {
        try await transport.send(OrderEndpoint.dispatchSummary.request)
    }

    func setDispatchStatus(wantsDispatch: Bool) async throws {
        let _: EmptyResponse = try await transport.send(
            OrderEndpoint.dispatchStatus.request,
            body: DispatchStatusRequest(wantsDispatch: wantsDispatch)
        )
    }
}
