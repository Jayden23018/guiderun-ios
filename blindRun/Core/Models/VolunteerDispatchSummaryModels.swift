import Foundation

// MARK: - Volunteer Dispatch Summary

struct DispatchStatusRequest: Codable, Sendable {
    let wantsDispatch: Bool
}

/// `GET /api/volunteer/dispatch-summary` 的 `notAvailableReasons` 取值。
///
/// 后端权威定义见 `demo/src/main/java/com/example/demo/entity/DispatchBlockReason.java`，
/// **后端有四个值**：`DISPATCH_DISABLED` / `NOT_VERIFIED` / `TRAINING_INCOMPLETE` / `OFFLINE`
/// （引导优先级：先认证 → 再完成必修培训 → 再开接单开关 → 最后上线定位）。
/// `TRAINING_INCOMPLETE` 是 2026-09-09 随后端迁移 `0043`（线上培训重新上线）加的。
///
/// 客户端刻意不再多定义后端不会下发的取值：Mock 曾造 `REGISTRATION_INCOMPLETE` /
/// `ACTIVE_ORDER`，导致 Mock 永远不会走 `NOT_VERIFIED` 分支，「整份首页数据被静默吞成
/// 全 nil」的解码 bug 因此活到了真机联调才暴露。新增取值必须先在后端枚举里存在。
///
/// 未知取值一律落到 `.unknown` 而不是解码抛错 —— 严格解码会让整份
/// `VolunteerDispatchSummaryResponse` 连同积分、覆盖范围、订单列表一起丢失。
enum VolunteerDispatchNotAvailableReason: String, Codable, CaseIterable, Sendable, UnknownFallbackDecodable {
    // MARK: 后端权威取值（DispatchBlockReason）
    case dispatchDisabled = "DISPATCH_DISABLED"
    case notVerified = "NOT_VERIFIED"
    /// 必修线上培训没做完（后端迁移 `0043`，2026-09-09）。
    ///
    /// 🚩 **这是「我上线了却收不到任何派单」唯一的告知通道。** 未完成必修培训的人被
    /// 后端 `ScoringService` 挡在候选池外 —— 他把可服务开关打开、首页显示「等待系统派单」，
    /// 然后永远等不到一张单。不认这个取值，屏幕上就只剩
    /// `unknown` 那句「请稍后重试或更新 App」，既不真也没用。
    ///
    /// ⚠️ 与 `.notVerified` **可以同时出现**，两者互不依赖：资质审核是管理员看材料，
    /// 培训是志愿者自己在 App 里做完，完全可以在等审核时把培训学完。
    case trainingIncomplete = "TRAINING_INCOMPLETE"
    case offline = "OFFLINE"
    /// 账号被平台停用（backend#880）。滑动解决不了，判定见 `VolunteerAvailabilityStatus`。
    case accountSuspended = "ACCOUNT_SUSPENDED"

    /// 后端新增原因时的兜底，避免整份响应解码失败。
    case unknown = "UNKNOWN"

    /// 刻意排除 `.unknown`：它不是一个真实原因，不应出现在任何遍历产生的选项里。
    static var allCases: [VolunteerDispatchNotAvailableReason] {
        [
            .dispatchDisabled,
            .notVerified,
            .trainingIncomplete,
            .offline,
            .accountSuspended
        ]
    }

    var displayText: String {
        switch self {
        case .dispatchDisabled:
            return "已关闭接单"
        case .notVerified:
            return "尚未完成身份核验"
        case .trainingIncomplete:
            return "尚未完成必修培训"
        case .offline:
            return "当前未在线"
        case .accountSuspended:
            return "账号已被平台限制，暂时不能接单"
        case .unknown:
            return "暂时无法接单，请稍后重试或更新 App"
        }
    }
}

struct VolunteerDispatchSummaryResponse: Codable, Sendable {
    let canDispatch: Bool?
    let notAvailableReasons: [VolunteerDispatchNotAvailableReason]?
    let wantsDispatch: Bool?
    let isOnline: Bool?
    let lastLat: Double?
    let lastLng: Double?
    let lastLocationAt: String?
    let coverageRadiusKm: Double?
    let isWithinServiceTime: Bool?
    let availableTimeSlots: [VolunteerAvailableTimeSlot]?
    let avgRating: Double?
    let totalRatings: Int?
    let totalDispatched: Int?
    let totalAccepted: Int?
    let totalDeclined: Int?
    let totalTimeout: Int?
    let totalCompleted: Int?
    let totalCancelled: Int?
    let acceptanceRate: Double?
    let activeOrders: [VolunteerDispatchSummaryActiveOrder]?
    let recentOrders: [VolunteerDispatchSummaryRecentOrder]?
    /// 此刻正在通话磨合的那一单（`PENDING_INTRO_CALL`），没有则 null（绝大多数时候）。
    ///
    /// 🚨 **它存在的唯一理由是冷启动恢复**，不是又一个可展示的字段。契约逐字
    /// （`api_spec.yaml` `introCallOrderId` 的 description）：那一态 `order.volunteer` 还是 null，
    /// `GET /api/orders/{id}` 恒 403、`/api/orders/mine` 也不返回 ——
    /// **志愿者杀掉 App 再打开就回不到通话页，只能等 20 分钟窗口超时，而盲人在等他。**
    /// 拿到这个 id 之后调 `GET /api/orders/{id}/intro-call` 取全部通话页数据。
    ///
    /// 🚨 **它不在 `activeOrders` 里，也不要合并进去**：人还没接单，
    /// 且那一态 `sharesLiveLocation()` 为 false，混进活跃订单会让位置协同在空转。
    let introCallOrderId: Int64?
    /// 已接单、**还没出发**的订单（`PENDING_ACCEPT` / `SCHEDULED_CONFIRMED`，后端 #774，iOS #471），按开跑时间升序。
    ///
    /// 🚨 **`nil` 与 `[]` 意思相反**（契约原话）：`[]` = 确实没有；`nil` = 这一块服务端没取到，
    /// 要回落到 `GET /api/orders/mine?role=VOLUNTEER&status=…`（`startAuxiliaryLoad`）。当成空列表就会把他的预约单抹掉。
    /// 🚨 **不要并进 `activeOrders`、也不要注册进位置协同**：这两态不共享实时位置，注册进去会让安全网空转。
    /// `var` 只为让既有构造点不必补参数；解码照常读。
    var upcomingOrders: [VolunteerDispatchSummaryActiveOrder]? = nil

    var completedCount: Int {
        totalCompleted ?? 0
    }

    var reasonText: String {
        let reasons = notAvailableReasons ?? []
        guard !reasons.isEmpty else {
            return canDispatch == true ? Self.onlineWaitingText : "服务端未返回不可接单原因"
        }
        // 全是未识别取值时不能拼出空串；混合时只展示能解释清楚的那些。
        let recognized = reasons.filter { $0 != .unknown }
        guard !recognized.isEmpty else {
            return VolunteerDispatchNotAvailableReason.unknown.displayText
        }
        return recognized.map(\.displayText).joined(separator: "、")
    }

    var dispatchStatusText: String {
        canDispatch == true ? Self.onlineWaitingText : reasonText
    }

    /// 可派单时首页派单卡和滑块读屏念的那句。后半句见 `VolunteerAvailabilityCopy.keepAppOpenNote`（#654）。
    static let onlineWaitingText = "已上线，等待系统派单。\(VolunteerAvailabilityCopy.keepAppOpenNote)"

    var coverageText: String {
        guard let coverageRadiusKm else { return "覆盖范围待同步" }
        return "当前覆盖约 \(coverageRadiusKm.cleanDisplay) 公里"
    }
}

struct VolunteerDispatchSummaryActiveOrder: Codable, Identifiable, Sendable {
    let orderId: Int64
    let status: RunOrderStatus
    let plannedStartTime: String?
    let plannedEndTime: String?
    let startAddress: String?
    let startLatitude: Double?
    let startLongitude: Double?
    let blindName: String?
    let blindPhoneMasked: String?
    let acceptedAt: String?

    var id: Int64 { orderId }

    var orderDetail: OrderDetailResponse {
        OrderDetailResponse(
            orderId: orderId,
            status: status,
            startAddress: startAddress,
            startLatitude: startLatitude,
            startLongitude: startLongitude,
            // 派单摘要契约里没有终点字段（`VolunteerDispatchSummary` 是接单前后共用的轻量摘要），
            // 这里不能编。要看终点走 `GET /api/orders/{id}` 的完整详情。
            endAddress: nil,
            endLatitude: nil,
            endLongitude: nil,
            plannedStart: plannedStartTime,
            plannedEnd: plannedEndTime,
            blindName: blindName,
            blindPhone: nil,
            volunteerPhone: nil,
            acceptedAt: acceptedAt,
            createdAt: nil,
            expectedDurationMinutes: nil,
            pacePreference: nil,
            routePreference: nil,
            routeNotes: nil,
            hasGuideDogThisRun: nil,
            specialNotes: nil,
            visionLevel: nil,
            tetherPreference: nil,
            chatPreference: nil
        )
    }
}

struct VolunteerDispatchSummaryRecentOrder: Codable, Identifiable, Sendable {
    let orderId: Int64
    let status: RunOrderStatus
    let plannedStartTime: String?
    let completedAt: String?
    let startAddress: String?
    let blindName: String?
    let rating: Int?
    /// 后端**至今没有**这个字段（契约与 `src/` 里 `points` 零命中，核于 2026-08-13），
    /// 所以它实际永远是 `nil`。字段本身保留：若后端将来真发积分，这是它的落点。
    /// 但**不再给它编造兜底值** —— 此前 `resolvedPointsDelta` 在 `nil` 时返回 100，
    /// 于是每张完成的订单卡都印着一个凭空生成的「+100」。
    let pointsDelta: Int?

    var id: Int64 { orderId }

    /// `nil` 时整行不显示，而不是显示 `--` 或编一个数。
    /// 这与「兜底之后无法区分真值和兜底值」那类缺陷相反：什么都不显示是可区分的。
    var pointsText: String? {
        guard let pointsDelta else { return nil }
        return pointsDelta > 0 ? "+\(pointsDelta)" : "\(pointsDelta)"
    }
}

private extension Double {
    var cleanDisplay: String {
        if rounded() == self {
            return String(Int(self))
        }
        return String(format: "%.1f", self)
    }
}
