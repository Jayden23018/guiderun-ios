//
//  MockAPIClient+IntroCall.swift
//  blindRun
//
//  从 MockAPIClient.swift 搬出的 接单前通话磨合 分段（订单流转在 +Order.swift，#895）。见面安排单（#755）是 #432 新加的。
//

import CoreLocation
import Foundation

extension MockAPIClient {

    // MARK: - 接单前通话磨合

    /// `GET /api/orders/{id}/intro-call`。
    ///
    /// 🚨 **按角色返回不同内容**，这正是这个端点最容易被实现错的地方，所以 Mock 也照演：
    /// 盲人拿明文号 + 掩码为 null，志愿者拿掩码 + 明文为 null。
    /// 两边都给全的 Mock 会让「掩码串不能拼 tel:」这条约束在开发期彻底隐形。
    func handleGetIntroCall(orderId: Int64) throws -> IntroCallView {
        guard let order = orders.first(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))
        }
        guard order.status == .pendingIntroCall else {
            throw APIError.serverError(ErrorResponse(
                code: "INTRO_CALL_NOT_ACTIVE", message: "这一轮通话已经结束了"))
        }
        let isBlind = mockRole == .blind
        #if DEBUG
        seedIntroCallPlanForUITestIfNeeded(orderId: orderId)
        #endif
        return IntroCallView(
            counterpartName: isBlind ? "李*" : "王*",
            counterpartPhone: isBlind ? "13800000002" : nil,
            counterpartPhoneMasked: isBlind ? nil : "138****0001",
            myDecision: introCallDecisions[orderId]?[mockRole ?? .unset]?.rawValue,
            windowEndsAt: ISO8601DateFormatter.aidRunFormatter.string(
                from: Date().addingTimeInterval(Self.mockIntroCallWindowMinutes * 60)
            ),
            // 这三项**双方角色都给**（契约：它们是「这一单的信息」不是「对方的信息」），
            // 且必须从真实订单取而不是写死 —— 冷启动恢复出来的通话页正是靠它们才不是一片空白，
            // 写死会让「恢复出来的页面显示的是不是这一单」在开发期永远验不出来。
            startAddress: order.startAddress,
            plannedStartTime: order.plannedStart,
            plannedEndTime: order.plannedEnd,
            startLatitude: order.startLatitude,
            startLongitude: order.startLongitude,
            plan: introCallPlans[orderId],
            counterpartUserId: Self.mockOrderVolunteerId
        )
    }

    /// `POST /api/orders/{id}/intro-call/decision`。
    ///
    /// 演的是后端 `IntroCallService.submitDecision` 的三条出路：任一方 `DECLINE` 立即结束本轮
    /// 并退回 `PENDING_MATCH`（**不是 `REMATCHING`** —— 通话没成时从来没有志愿者接过单）；
    /// 双方都 `ACCEPT` 才转 `PENDING_ACCEPT`；只有一方表态就存下来等另一方，
    /// **且不告诉对方**（无声）。
    func handleIntroCallDecision(orderId: Int64, body: (any Encodable & Sendable)?) throws -> ApiSuccessResponse {
        guard let index = orders.firstIndex(where: { $0.orderId == orderId }),
              orders[index].status == .pendingIntroCall else {
            throw APIError.serverError(ErrorResponse(
                code: "INTRO_CALL_NOT_ACTIVE", message: "这一轮通话已经结束了"))
        }
        guard let data = try? JSONEncoder().encode(MockAnyEncodable(body)),
              let request = try? JSONDecoder().decode(IntroCallDecisionRequest.self, from: data) else {
            throw APIError.serverError(ErrorResponse(code: "VALIDATION_ERROR", message: "请求格式错误"))
        }
        let role = mockRole ?? .unset
        if request.decision == .accept {
            try checkIntroCallPlanGate(orderId: orderId, role: role, planVersion: request.planVersion)
        }
        var decisions = introCallDecisions[orderId] ?? [:]
        decisions[role] = request.decision
        introCallDecisions[orderId] = decisions

        if request.decision == .decline {
            orders[index] = updateOrderStatus(orders[index], to: .pendingMatch)
            endIntroCallRound(orderId: orderId)
        } else if decisions[.blind] == .accept, decisions[.volunteer] == .accept {
            // 🚩 **这里也要问 `isFarFuture`。** 后端 `OrderStatus.java` 逐字写着
            // 「两个接单入口都要问它 —— 这个仓库已经为『接单入口有两个』漏过两次」，
            // 而通话磨合成单（`IntroCallService.confirmMatch`）正是第二个入口。
            //
            // 对 Mock 尤其要紧：客户端对陌生人一律发 `INTERESTED`（AGENTS §5），
            // 所以开发期走到的**主路径就是这一条** —— 只在 `handleAcceptOrder` 那边问的话，
            // 跨天预约那一屏在 Mock 里实际上仍然走不到，而那正是镜像这个阈值的全部理由。
            let target: RunOrderStatus = Self.isFarFuture(orders[index]) ? .scheduledConfirmed : .pendingAccept
            orders[index] = updateOrderStatus(
                orders[index],
                to: target,
                volunteerPhone: "13800000002",
                meetupPlan: introCallPlans[orderId]
            )
            endIntroCallRound(orderId: orderId)
        }
        return ApiSuccessResponse(success: true, message: nil)
    }

    /// `POST /api/orders/{id}/intro-call/unreachable`（仅志愿者）。
    /// 与 `DECLINE` 的区别在后端的统计口径，订单侧的结果相同：退回派单队列。
    func handleIntroCallUnreachable(orderId: Int64) throws -> ApiSuccessResponse {
        guard let index = orders.firstIndex(where: { $0.orderId == orderId }),
              orders[index].status == .pendingIntroCall else {
            throw APIError.serverError(ErrorResponse(
                code: "INTRO_CALL_NOT_ACTIVE", message: "这一轮通话已经结束了"))
        }
        orders[index] = updateOrderStatus(orders[index], to: .pendingMatch)
        endIntroCallRound(orderId: orderId)
        return ApiSuccessResponse(success: true, message: nil)
    }

    /// `POST /api/orders/{id}/intro-call/notify-incoming`（仅盲人）。真实后端只推一条通知，
    /// 不改订单，所以这里也只回成功 —— 客户端本来就 fire-and-forget，不等这个响应。
    func handleIntroCallNotifyIncoming(orderId: Int64) throws -> ApiSuccessResponse {
        guard let order = orders.first(where: { $0.orderId == orderId }),
              order.status == .pendingIntroCall else {
            throw APIError.serverError(ErrorResponse(
                code: "INTRO_CALL_NOT_ACTIVE", message: "这一轮通话已经结束了"))
        }
        return ApiSuccessResponse(success: true, message: nil)
    }

    // MARK: - 见面安排单（#755）

    /// Mock 的通话窗口。`GET /intro-call` 每次都回「现在 + 这么多分钟」，安排单的提前量也按它算。
    static let mockIntroCallWindowMinutes: TimeInterval = 20
    /// 镜像 `app.intro-call.plan-max-submissions-per-round`（默认 10）。
    static let mockIntroCallPlanMaxSubmissions = 10
    /// 镜像 `app.intro-call.plan-max-relocation-meters`（默认 3000）。
    static let mockIntroCallPlanMaxRelocationMeters: CLLocationDistance = 3000

    /// 本轮结束（没约成或约成）：表态、安排单、提交次数一起清掉。后端没约成时删掉本轮全部版本，
    /// 约成时把安排单写进订单 —— 两种情况下「这一轮的安排单」都不再存在。
    func endIntroCallRound(orderId: Int64) {
        introCallDecisions[orderId] = nil
        introCallPlans[orderId] = nil
        introCallPlanSubmissionCounts[orderId] = nil
    }

    /// `decision=ACCEPT` 前的安排单闸门，逐行照契约 `POST /intro-call/decision` 那张两态表：
    ///
    /// | | 开关关（缺省） | 开关开 |
    /// |---|---|---|
    /// | 陪跑员 `ACCEPT` | 照旧可用 | 没提交过安排单 → `REQUIRED` |
    /// | 跑者 `ACCEPT`、本轮没有安排单 | 不带版本照旧成单 | `REQUIRED` |
    /// | 跑者 `ACCEPT`、本轮有安排单 | 必带最新版本，否则 `STALE` | 同左 |
    /// | 带了 `planVersion` | 没有安排单 → `REQUIRED`，不是最新 → `STALE` | 同左 |
    func checkIntroCallPlanGate(orderId: Int64, role: UserRole, planVersion: Int?) throws {
        let latest = introCallPlans[orderId]
        switch role {
        case .volunteer:
            if introCallPlanRequired && latest == nil { throw Self.introCallPlanError("INTRO_CALL_PLAN_REQUIRED") }
        case .blind:
            if let planVersion {
                guard let latest else { throw Self.introCallPlanError("INTRO_CALL_PLAN_REQUIRED") }
                guard latest.version == planVersion else { throw Self.introCallPlanError("INTRO_CALL_PLAN_STALE") }
            } else if latest != nil {
                throw Self.introCallPlanError("INTRO_CALL_PLAN_STALE")
            } else if introCallPlanRequired {
                throw Self.introCallPlanError("INTRO_CALL_PLAN_REQUIRED")
            }
        default:
            break
        }
    }

    private static func introCallPlanError(_ code: String) -> APIError {
        let messages = [
            "INTRO_CALL_PLAN_REQUIRED": "这一轮还没有见面安排单",
            "INTRO_CALL_PLAN_STALE": "见面安排已更新，请重新确认",
        ]
        return APIError.serverError(ErrorResponse(code: code, message: messages[code] ?? code))
    }

    /// `PUT /api/orders/{id}/intro-call/plan`（仅陪跑员）。
    ///
    /// 演后端的几条规矩：提交即陪跑员「合适」、每次 `version + 1` 并作废盲人之前的确认、
    /// 与最新一版内容相同的重发不加版本、与原约相同的值归一成 `null`、被拒的提交也计数。
    /// 时段冲突（`INTRO_CALL_PLAN_TIME_UNAVAILABLE` / `VOLUNTEER_ALREADY_ENGAGED`）Mock 没有别的单可撞，不演。
    func handleSubmitIntroCallPlan(orderId: Int64, body: (any Encodable & Sendable)?) throws -> IntroCallPlanView {
        guard mockRole == .volunteer else {
            throw APIError.serverError(ErrorResponse(code: "NOT_ORDER_PARTICIPANT", message: "不是这一轮通话的候选陪跑员"))
        }
        guard let index = orders.firstIndex(where: { $0.orderId == orderId }),
              orders[index].status == .pendingIntroCall else {
            throw APIError.serverError(ErrorResponse(
                code: "INTRO_CALL_NOT_ACTIVE", message: "这一轮通话已经结束了"))
        }
        guard let data = try? JSONEncoder().encode(MockAnyEncodable(body)),
              let submitted = try? JSONDecoder().decode(IntroCallPlanView.self, from: data) else {
            throw APIError.serverError(ErrorResponse(code: "VALIDATION_ERROR", message: "请求格式错误"))
        }
        let used = introCallPlanSubmissionCounts[orderId] ?? 0
        let tooMany = APIError.serverError(ErrorResponse(
            code: "INTRO_CALL_PLAN_TOO_MANY_SUBMISSIONS", message: "这一轮提交次数已到上限"))
        let normalized: IntroCallPlanView
        do {
            normalized = try Self.normalizedIntroCallPlan(
                submitted, original: orders[index], locationUnverified: introCallPlanLocationUnverified
            )
        } catch {
            guard used < Self.mockIntroCallPlanMaxSubmissions else { throw tooMany }
            introCallPlanSubmissionCounts[orderId] = used + 1
            throw error
        }
        // 弱网重发先于上限判：到顶之后重发上一版，拿回的应当是那一版而不是「次数到顶」。
        let latest = introCallPlans[orderId]
        if let latest, Self.sameIntroCallPlanContent(latest, normalized) {
            return latest
        }
        guard used < Self.mockIntroCallPlanMaxSubmissions else { throw tooMany }
        introCallPlanSubmissionCounts[orderId] = used + 1
        var stored = normalized
        stored.version = (latest?.version ?? 0) + 1
        stored.submittedAt = DateFormatter.aidRunBackendLocalDateTime.string(from: Date())
        introCallPlans[orderId] = stored
        var decisions = introCallDecisions[orderId] ?? [:]
        decisions[.volunteer] = .accept
        decisions[.blind] = nil
        introCallDecisions[orderId] = decisions
        return stored
    }

    #if DEBUG
    /// 替陪跑员那一侧提交安排单。单设备上没有它，盲人端「听安排、做确认」那一步在 Mock 里走不到 ——
    /// 与 `simulateIntroCallDecisionForTesting` 同一个理由。
    @discardableResult
    func simulateIntroCallPlanSubmissionForTesting(
        orderId: Int64,
        plan: IntroCallPlanRequest
    ) throws -> IntroCallPlanView {
        let savedRole = mockRole
        mockRole = .volunteer
        defer { mockRole = savedRole }
        return try handleSubmitIntroCallPlan(orderId: orderId, body: plan)
    }

    /// 演示用的一版安排单，照视觉稿 v2 的示例：开跑推迟 30 分钟（时长不变）、集合点往北挪约 800 米到东门、
    /// 填见面位置与两人上衣颜色。订单页 Mock 面板「模拟陪跑员提交见面安排」与 UI 用例都用它。
    static func demoIntroCallPlan(for order: OrderDetailResponse) -> IntroCallPlanRequest {
        let start = order.plannedStart?.nilIfBlank?.backendTimestamp.map { $0.addingTimeInterval(30 * 60) }
        let place = order.startLatitude.flatMap { lat in
            order.startLongitude.map { lng in
                // 纬度 +0.0072° ≈ 800 米，在 3 公里上限之内。
                IntroCallPlanRequest.Place(address: "朝阳公园东门", latitude: lat + 0.0072, longitude: lng)
            }
        }
        return IntroCallPlanRequest(
            plannedStart: start,
            place: place,
            meetSpotNote: "东门保安亭左侧",
            volunteerTopColor: .red,
            runnerTopColor: .blue
        )
    }

    /// UI 用例要直接落在 B3：`AIDRUN_UI_TEST_SEED_INTRO_CALL_PLAN=1` 时，种子单第一次被拉通话数据就替陪跑员交一版。
    /// 「第一次」= 这一轮还没有任何提交记录 —— 确认 / 换人之后本轮结束、记录清空，不会在下一轮自己冒出来
    /// （下一轮要先回到 `PENDING_INTRO_CALL`，UI 用例不走到那一步）。
    func seedIntroCallPlanForUITestIfNeeded(orderId: Int64) {
        guard ProcessInfo.processInfo.environment["AIDRUN_UI_TEST_SEED_INTRO_CALL_PLAN"] == "1",
              introCallPlanSubmissionCounts[orderId] == nil,
              let order = orders.first(where: { $0.orderId == orderId }) else { return }
        _ = try? simulateIntroCallPlanSubmissionForTesting(orderId: orderId, plan: Self.demoIntroCallPlan(for: order))
    }
    #endif

    /// 后端按新坐标逆地理算出的集合点地址（backend#1092）。故意与陪跑员选的 POI 名称不同：
    /// 客户端要展示和朗读返回体里的这一句，回显本地填的文字在 Mock 里一眼就能看出来。
    static let mockResolvedStartAddress = "北京市朝阳区朝阳公园南路1号"

    /// 安排单里的新集合点算不算「改了地点」。超距 422；坐标与订单此刻的集合点相同 = 没改，地址文字不看（backend#1092）；
    /// 改了而地址算不出 → 503（`locationUnverified` 演这一种）。改了时地址用 `mockResolvedStartAddress`，陪跑员填的不作数。
    private static func movedIntroCallPlace(
        latitude lat: Double,
        longitude lng: Double,
        original: OrderDetailResponse,
        locationUnverified: Bool
    ) throws -> Bool {
        if let originalLat = original.startLatitude, let originalLng = original.startLongitude,
           CLLocation(latitude: lat, longitude: lng).distance(from: CLLocation(latitude: originalLat, longitude: originalLng))
            > mockIntroCallPlanMaxRelocationMeters {
            throw APIError.serverError(ErrorResponse(code: "INTRO_CALL_PLAN_TOO_FAR_FROM_ORIGINAL", message: "新集合点离原约太远"))
        }
        guard lat != original.startLatitude || lng != original.startLongitude else { return false }
        guard !locationUnverified else {
            throw APIError.serverError(ErrorResponse(code: "INTRO_CALL_PLAN_LOCATION_UNVERIFIED", message: "暂时核实不了新地点，可以先不改地点提交"))
        }
        return true
    }

    private static func normalizedIntroCallPlan(
        _ submitted: IntroCallPlanView,
        original: OrderDetailResponse,
        locationUnverified: Bool
    ) throws -> IntroCallPlanView {
        func reject(_ code: String, _ message: String) -> APIError {
            APIError.serverError(ErrorResponse(code: code, message: message))
        }
        // 地点三项同传同不传。
        let address = submitted.startAddress?.nilIfBlank
        let placeParts = [address != nil, submitted.startLatitude != nil, submitted.startLongitude != nil]
        guard placeParts.allSatisfy({ $0 }) || placeParts.allSatisfy({ !$0 }) else {
            throw reject("BAD_REQUEST", "地址与坐标需要一起传")
        }
        var result = IntroCallPlanView(version: nil)
        if address != nil, let lat = submitted.startLatitude, let lng = submitted.startLongitude,
           try movedIntroCallPlace(latitude: lat, longitude: lng, original: original, locationUnverified: locationUnverified) {
            result.startAddress = mockResolvedStartAddress
            result.startLatitude = lat
            result.startLongitude = lng
        }
        // 时间：只传开始时按原时长平移结束；与原约相同的值归一成 null。
        let originalStart = original.plannedStart?.nilIfBlank?.backendTimestamp
        let originalEnd = original.plannedEnd?.nilIfBlank?.backendTimestamp
        // 传了却解析不出就拒（后端是 400），不许静默当成「按原约」—— 否则客户端时间格式写错在开发期永远看不出来。
        func parsedTime(_ raw: String?) throws -> Date? {
            guard let raw = raw?.nilIfBlank else { return nil }
            guard let date = raw.backendTimestamp else { throw reject("VALIDATION_ERROR", "时间格式不正确") }
            return date
        }
        let submittedStart = try parsedTime(submitted.plannedStartTime)
        let submittedEnd = try parsedTime(submitted.plannedEndTime)
        let start = submittedStart ?? originalStart
        var end = submittedEnd ?? originalEnd
        if submittedEnd == nil, let submittedStart, let originalStart, let originalEnd {
            end = submittedStart.addingTimeInterval(originalEnd.timeIntervalSince(originalStart))
        }
        if let start, start != originalStart {
            let lead = (TimeInterval(AppConstants.Timing.minimumBookingLeadMinutes) + mockIntroCallWindowMinutes) * 60
            guard start.timeIntervalSinceNow >= lead else {
                throw reject("APPOINTMENT_TOO_SOON", "新时间离现在太近")
            }
            result.plannedStartTime = DateFormatter.aidRunBackendLocalDateTime.string(from: start)
        }
        if let end, end != originalEnd {
            result.plannedEndTime = DateFormatter.aidRunBackendLocalDateTime.string(from: end)
        }
        if let note = submitted.meetSpotNote?.nilIfBlank {
            guard note.count <= IntroCallMeetupPlan.meetSpotNoteMaxLength else {
                throw reject("VALIDATION_ERROR", "具体见面位置不超过 30 字")
            }
            result.meetSpotNote = note
        }
        result.volunteerTopColor = submitted.volunteerTopColor
        result.runnerTopColor = submitted.runnerTopColor
        return result
    }

    private static func sameIntroCallPlanContent(_ lhs: IntroCallPlanView, _ rhs: IntroCallPlanView) -> Bool {
        var left = lhs, right = rhs
        left.version = nil; right.version = nil
        left.submittedAt = nil; right.submittedAt = nil
        return left == right
    }

    /// `POST /api/orders/{id}/review`。
    ///
    /// 此前无条件回成功、也不留存 —— 于是 `REVIEW_ALREADY_SUBMITTED` 那条分支在开发期
    /// 一次都走不到，而它恰恰是「重进已完成订单再点提交」的必经之路。
    /// 两条前置校验对齐后端 `ReviewService:57`（非 COMPLETED）与 `:62`（重复提交）。
    func handleReview(orderId: Int64, body: (any Encodable & Sendable)?) throws -> ApiSuccessResponse {
        guard let order = orders.first(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))
        }
        guard order.status == .completed else {
            throw APIError.serverError(ErrorResponse(
                code: "ORDER_STATUS_NOT_ALLOWED", message: "订单未完成，暂不能评价"))
        }
        guard orderReviews[orderId] == nil else {
            throw APIError.serverError(ErrorResponse(
                code: "REVIEW_ALREADY_SUBMITTED", message: "已评价过此订单"))
        }
        guard let data = try? JSONEncoder().encode(MockAnyEncodable(body)),
              let request = try? JSONDecoder().decode(CreateReviewRequest.self, from: data) else {
            throw APIError.serverError(ErrorResponse(code: "VALIDATION_ERROR", message: "请求格式错误"))
        }
        orderReviews[orderId] = OrderReview(
            orderId: orderId,
            rating: request.rating,
            level: nil,
            comment: request.comment,
            createdAt: Self.backendLocalTimestamp()
        )
        return ApiSuccessResponse(success: true, message: nil)
    }

    /// `GET /api/orders/{id}/reviews`。尚未评价时 `data` 为 null，**不是 404**。
    func handleGetReview(orderId: Int64) throws -> OrderReviewEnvelope {
        guard orders.contains(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))
        }
        return OrderReviewEnvelope(data: orderReviews[orderId])
    }

    /// `GET /api/orders/{id}/status-logs`。裸数组，最新在前。
    /// 订单不存在时后端抛 `IllegalArgumentException` → **400 `BAD_REQUEST`，不是 404**
    /// （`OrderController.java:261-262`）。
    func handleGetStatusLogs(orderId: Int64) throws -> [OrderStatusLog] {
        guard orders.contains(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "BAD_REQUEST", message: "订单不存在"))
        }
        return orderStatusLogs[orderId] ?? []
    }

    /// 开分享链接。**幂等**：同一单重复调返回同一条链接，与后端一致
    /// （换令牌会让已经发出去的那条失效，家属只看到「分享已结束」，分不清是跑完了还是链接被换了）。
    func handleCreateShareLink(orderId: Int64) throws -> ShareLinkResponse {
        guard let order = orders.first(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))
        }
        guard order.status.offersRunPlanShare else {
            throw APIError.serverError(ErrorResponse(
                code: "SHARE_ORDER_ALREADY_FINISHED",
                message: "订单已结束，不能再新开分享链接"
            ))
        }
        if let existing = shareLinks[orderId] {
            return existing
        }
        // 令牌放 **fragment**，与契约同形。Mock 里也照做的理由：这一条正是「客户端不许重新拼链接」
        // 那条约束的载体，Mock 里写成 `?t=` 会让测试在一个错误形状上过绿。
        //
        // 域名用 RFC 2606 保留的 `example.com`：真实分享域名由后端下发，
        // 客户端一个字都不该知道。`guard.mjs` 的 `server-addr` 白名单也只放行这一族。
        let token = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(43))
        let link = ShareLinkResponse(
            shareUrl: "https://example.com/share.html#\(token)",
            expiresAt: Self.backendLocalTimestamp()
        )
        shareLinks[orderId] = link
        return link
    }

    /// 停分享。**幂等**：没有可撤销的链接时同样成功（后端返 204）。
    func handleRevokeShareLink(orderId: Int64) throws -> EmptyResponse {
        guard orders.contains(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))
        }
        shareLinks.removeValue(forKey: orderId)
        return EmptyResponse()
    }

    /// 记一条状态变更。后端在每个状态流转点都写一条（12 处 `logStatusChange`），
    /// Mock 把它收在 `updateOrderStatus` 一处 —— 那是所有状态改动的唯一出口，
    /// 逐个调用点补记漏一处就是审计链断裂。
    func appendStatusLog(
        orderId: Int64,
        from: RunOrderStatus?,
        to: RunOrderStatus,
        remark: String
    ) {
        let log = OrderStatusLog(
            id: nextStatusLogId,
            fromStatus: from,
            toStatus: to,
            changedAt: Self.backendLocalTimestamp(),
            remark: remark
        )
        nextStatusLogId += 1
        orderStatusLogs[orderId, default: []].insert(log, at: 0)
    }

    /// 后端 `LocalDateTime` 的无时区串（`2026-08-04T09:05:03`），与 `String.backendLocalDate` 对得上。
    static func backendLocalTimestamp() -> String {
        DateFormatter.aidRunBackendLocalDateTime.string(from: Date())
    }
}
