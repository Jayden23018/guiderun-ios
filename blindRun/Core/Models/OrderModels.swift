import Foundation

// MARK: - Order Status

enum BlindRunnerOrderRoute: String, Sendable {
    case tracking
    case inService
    case completion
    case terminal
}

enum RunOrderStatus: String, Codable, CaseIterable, Sendable {
    case pendingMatch = "PENDING_MATCH"
    /// 接单前通话磨合（后端迁移 `0031`）。候选志愿者选了「有意向，想先聊聊」，订单**锁定给他**，
    /// 等盲人打过电话、双方各自表态；都说合适才转 `PENDING_ACCEPT`，任一方不合适或窗口超时
    /// （20 分钟）退回 `PENDING_MATCH` 换下一位，满 3 轮转 `NO_VOLUNTEER`。
    ///
    /// ⚠️ **这一态还没有志愿者接单**：后端 `order.volunteer` 恒为 null，候选人只存在于
    /// `dispatchCurrentVolunteerId`（`IntroCallService.markInterested`）。两个直接后果：
    /// - 志愿者调 `GET /api/orders/{id}` 会被 `OrderQueryService.getOrder` 判 403 —— 他这一刻
    ///   拿不到 `OrderDetailResponse`，志愿者侧通话页只能吃派单载荷 + `IntroCallView`。
    /// - `volunteerPhone` 也不会有值，所以本状态下的拨号一律走通话专用接口，
    ///   不走 `offersVolunteerCall` 那条双向下发号码的老路径。
    case pendingIntroCall = "PENDING_INTRO_CALL"
    /// 已确认的预约单：志愿者已定，但距开跑还早（跨天预约，后端迁移 `0041`）。
    /// 接单时距开跑超过 `app.order.scheduled-ahead-threshold-minutes`（默认 240 分钟）就落这一态，
    /// 而不是 `PENDING_ACCEPT`；要等志愿者调 `POST /api/orders/{id}/confirm-departure` 才进出发流程。
    ///
    /// 🚩 **这一态双向下发明文电话**（`OrderStatus.allowsCounterpartCall()` 判 true），
    /// 是后端那条「下发窗口 = 汇合窗口，不多一秒」原则的**唯一例外**：跨天单在开跑前 1–7 天就定了人，
    /// 而这期间改期 / 改地点必须联系得上对方 —— 联系不上就只能取消重派，
    /// 而重派抢不回同一个人（远期单的候选池两天后是谁在线完全未知）。
    /// 泄露面与 `PENDING_ACCEPT` 相同（志愿者已唯一确定），订单一终结即失效。
    ///
    /// ⚠️ 实时位置**不推**（后端 `sharesLiveLocation()` 判 false）：距开跑还有几天，
    /// 推位置既无意义又是持续的位置泄露。
    ///
    /// ⚠️ **没有 `→ NO_VOLUNTEER` 这条边**：人已经定下来了，「无人接单」在这一态不是可能的结局；
    /// 闸门到点未确认时先退回 `REMATCHING`，再由派单窗口判（后端 `OrderStatus.canTransitionTo`）。
    case scheduledConfirmed = "SCHEDULED_CONFIRMED"
    case pendingAccept = "PENDING_ACCEPT"
    case inProgress = "IN_PROGRESS"
    case driverEnRoute = "DRIVER_EN_ROUTE"
    case driverArrived = "DRIVER_ARRIVED"
    case completed = "COMPLETED"
    case cancelled = "CANCELLED"
    case rematching = "REMATCHING"
    case noVolunteer = "NO_VOLUNTEER"
    /// 后端新增状态时的兜底。**不是后端会发的值**，只在解码遇到不认识的字符串时产生。
    case unknown = "UNKNOWN"

    /// 兜底解码：合成的 `decodeIfPresent` 只对「字段缺失/为 null」宽容，
    /// 对「值存在但不认识」会抛 `dataCorrupted`，把**整条**响应带崩
    /// （`OrderDetailResponse` / `OrderResponse` / `OrderTrackResponse` /
    /// `VolunteerLocationData` / `VolunteerDispatchSummary*` 全部走这个枚举）。
    /// 后端往订单状态机里加一个值就够让订单主干页面整页空白，所以在枚举层一次兜住，
    /// 而不是逐个字段改成 `String` + 映射。与
    /// `VolunteerDispatchNotAvailableReason` 是同一套写法。
    init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        self = RunOrderStatus(rawValue: rawValue) ?? .unknown
    }

    /// 刻意排除 `.unknown`：它不是一个真实状态，不该出现在状态机遍历（`canReach`）或任何选项列表里。
    ///
    /// 🚩 **这是全枚举唯一一处编译器管不到的清单。** 新增 case 时它不会红，而漏了它的症状是静默的：
    /// `AppRealtimeCoordinator.canReach` 的图遍历只走 `allCases`，遍历不到的状态会让
    /// REST 对账把一次**真实**迁移判成非法（`rejectedInvalid`），页面就永久停在旧状态上。
    /// 加 case 之后请连同 `OrderEnumLeniencyDecodingTests.testUnknownIsExcludedFromAllCases`
    /// 里那个计数一起改 —— 那条用例是这份清单唯一的看门人。
    static var allCases: [RunOrderStatus] {
        [
            .pendingMatch,
            .pendingIntroCall,
            .scheduledConfirmed,
            .pendingAccept,
            .inProgress,
            .driverEnRoute,
            .driverArrived,
            .completed,
            .cancelled,
            .rematching,
            .noVolunteer
        ]
    }

    var displayName: String {
        switch self {
        case .pendingMatch: return "系统派单中"
        case .pendingIntroCall: return "等待通话确认"
        // 「已约好」而不是「待确认」：对盲人这一态的事实就是**人已经定了**，
        // 待确认的是志愿者临期那一下，不是这一单成没成。说成待确认会让他以为还可能落空。
        case .scheduledConfirmed: return "已约好"
        case .pendingAccept: return "待出发"
        case .inProgress: return "进行中"
        case .driverEnRoute: return "陪跑员出发中"
        case .driverArrived: return "陪跑员已到达"
        case .completed: return "已完成"
        case .cancelled: return "已取消"
        case .rematching: return "重新匹配中"
        case .noVolunteer: return "暂无陪跑员"
        case .unknown: return "状态未知"
        }
    }

    var isTerminal: Bool {
        switch self {
        case .completed, .cancelled, .noVolunteer:
            return true
        default:
            return false
        }
    }

    /// Whether blind runner should keep polling for updates
    var shouldPoll: Bool {
        switch self {
        // `.scheduledConfirmed` 在列：它不是终态，且会在志愿者临期确认时转 `PENDING_ACCEPT`。
        // 代价是打开一张三天后的单也会每 5 秒轮一次 —— 只在页面打开期间，与 `.pendingMatch` 同档。
        case .pendingMatch, .pendingIntroCall, .scheduledConfirmed, .pendingAccept, .inProgress, .driverEnRoute, .driverArrived, .rematching:
            return true
        case .completed, .cancelled, .noVolunteer:
            return false
        // 继续轮询：`.unknown` 表示「我不认识后端给的状态」，不表示订单结束。
        // 停轮询会把页面永久钉死在未知态；继续轮询则会在状态推进到本客户端认识的值时自愈。
        // 代价是后端若新增的是**终态**，会一直轮询到用户离开页面 —— 相较之下这个代价更小。
        case .unknown:
            return true
        }
    }

    /// Blind-runner cancellation states. Volunteer cancellation is role-scoped below.
    var canCancel: Bool {
        canBlindRunnerCancel
    }

    var canBlindRunnerCancel: Bool {
        switch self {
        // `.pendingIntroCall` 在列是后端明写的（`OrderLifecycleService.cancelOrder` 的盲人分支
        // 逐字写着「通话磨合期盲人随时可以放弃这一单」）：聊到一半发现今天不想跑了是正常的，
        // 漏掉会把人困在通话态直到窗口超时。
        // `.scheduledConfirmed` 在列：后端 `canTransitionTo` 明写这一态可进 `CANCELLED`，
        // 且盲人是唯一能把它送进终态的一方。跨天单尤其需要 —— 约在三天后的事情最容易变卦。
        case .pendingMatch, .pendingIntroCall, .scheduledConfirmed, .pendingAccept, .rematching:
            return true
        default:
            return false
        }
    }

    var canVolunteerCancel: Bool {
        switch self {
        // `.scheduledConfirmed` 在列：这一态志愿者已经接了单（`order.volunteer` 已落库），
        // 取消进 `REMATCHING`，与 `PENDING_ACCEPT` 同一条边。它就是入口设计里那个「去不了」。
        case .scheduledConfirmed, .pendingAccept, .driverEnRoute, .driverArrived, .inProgress:
            return true
        default:
            return false
        }
    }

    func canCancel(as role: UserRole) -> Bool {
        switch role {
        case .blind:
            return canBlindRunnerCancel
        case .volunteer:
            return canVolunteerCancel
        case .unset:
            return false
        }
    }

    /// Whether the blind runner may trigger the in-run SOS. Enabled in `IN_PROGRESS` only:
    /// that is the one state where the live escort session is guaranteed to be holding a fresh
    /// real coordinate, and the one the backend's participant check accepts for this role.
    var canBlindRunnerTriggerEmergency: Bool {
        self == .inProgress
    }

    /// Whether the escorting volunteer may raise the SOS on the blind runner's behalf.
    ///
    /// Held at `false` until 2026-07-31 because `EmergencyService.triggerEmergency` keyed the event
    /// on the *triggering* user: a volunteer-initiated SOS pushed the alert back to the volunteer who
    /// pressed it, never reached the blind runner, and escalated to the *volunteer's* emergency
    /// contacts. The backend now resolves `victimId` from the order participant, tags the source with
    /// `TriggerType.VOLUNTEER_BUTTON`, and pushes `EMERGENCY_TRIGGERED_BY_VOLUNTEER` to the blind
    /// runner (handoff.md 2026-07-31). Same `IN_PROGRESS`-only gate as the blind runner's own entry.
    var canVolunteerTriggerEmergency: Bool {
        self == .inProgress
    }

    func canTriggerEmergency(as role: UserRole) -> Bool {
        switch role {
        case .blind:
            return canBlindRunnerTriggerEmergency
        case .volunteer:
            return canVolunteerTriggerEmergency
        case .unset:
            return false
        }
    }

    var blindRunnerRoute: BlindRunnerOrderRoute {
        switch self {
        // `.pendingIntroCall` 归跟踪侧：通话还在接单**之前**，不是服务中。
        // `.scheduledConfirmed` 同归跟踪侧：人定了但陪跑还没开始，页面要做的是展示与拨号，
        // 不提供开始/结束这类破坏性操作。
        case .pendingMatch, .pendingIntroCall, .scheduledConfirmed, .pendingAccept, .driverEnRoute, .driverArrived, .rematching:
            return .tracking
        case .inProgress:
            return .inService
        case .completed:
            return .completion
        case .cancelled, .noVolunteer:
            return .terminal
        // 落到只读的跟踪页：那是唯一不提供取消/开始/结束等破坏性操作的落点。
        case .unknown:
            return .tracking
        }
    }

    /// 陪跑员此刻正走在这一单里（设计交付 v3 §4.4.1 那一行的「已出发 / 汇合 / 跑步中 / 等待中」）。
    ///
    /// 用途只有一个：新邀请进来时**不推不震不弹**，暂存到陪跑结束
    /// （`VolunteerInvitePresentation.resolve`）。
    ///
    /// 🚩 **`.scheduledConfirmed` 与 `.pendingAccept` 刻意为 false。** 设计稿把
    /// 「订单页『约好』状态」明确列在**横幅**那一行 —— 人还没出门，打断他一下是对的；
    /// 而「等待中」不是独立状态，它是 `.driverArrived` 等满 15 分钟的样子，已经包含在内。
    ///
    /// 穷举 switch：后端加状态时编译器逼一次决策（同 `disclosesBlindRunnerNotesToVolunteer`）。
    /// `.unknown` 归 false —— 认不出的状态下宁可多弹一张卡，也好过把邀请静默吞掉。
    var isEscortUnderway: Bool {
        switch self {
        case .driverEnRoute, .driverArrived, .inProgress:
            return true
        case .pendingMatch, .pendingIntroCall, .scheduledConfirmed, .pendingAccept,
             .completed, .cancelled, .rematching, .noVolunteer, .unknown:
            return false
        }
    }

    var canFinishService: Bool {
        self == .inProgress
    }

    var canStartService: Bool {
        self == .driverArrived
    }

    /// 盲人端「陪跑员已到达」的通用一句（状态说明、状态播报、语音状态查询共用）。
    ///
    /// 原来这里是 `arrivedWaitingCopy`「请等待志愿者开始服务。服务开始前不能结束订单」：
    /// 盲人听到的是「你等着」，陪跑员误点结束时听到的是「请等待志愿者」—— 对两个人都不对。
    /// 后端 #346 起盲人按「开始跑步」就开跑；陪跑员先按会被同意闸拦下（#307），直到跑者也按过。
    ///
    /// 曾经也会被陪跑员端念到，所以措辞写成了对两个人都为真；#333 起陪跑员端改用
    /// `RunOrderStatus.volunteerAnnouncement`，这一句只对盲人说了（措辞暂未收窄）。
    /// 不写「你或志愿者都可以开始」，那半句在同意闸下不成立。
    /// 不写「轻点下方」：首页与语音状态查询也用这一句，那里没有那枚按钮。「先核对对方姓氏」见 #660 B-15。
    static let blindRunnerArrivedCopy = "陪跑员已到达约定地点。按开始前，先核对对方姓氏。见面后，在订单页按「开始跑步」出发。"

    var startServiceBlockedMessage: String {
        switch self {
        case .inProgress:
            return "服务已开始，不能重复开始。"
        case .completed:
            return "服务已完成，不能开始服务。"
        case .cancelled, .noVolunteer:
            return "订单已结束，不能开始服务。"
        default:
            return "陪跑员还没到集合点，暂时不能开始。"
        }
    }

    var finishBlockedMessage: String {
        switch self {
        // 这一句只给陪跑员听（`VolunteerInServiceViewModel.complete` 的守卫）。
        case .driverArrived:
            return "还没开始跑步，不能结束陪跑。见面后先按「开始跑步」。"
        case .completed:
            return "服务已完成，不能重复结束。"
        case .cancelled, .noVolunteer:
            return "订单已结束，不能结束服务。"
        default:
            return "还没开始跑步，不能结束。"
        }
    }

}

// MARK: - Pace & Route Preferences

/// 偏好枚举既进（`OrderDetailResponse` / `BlindProfileResponse` / `VolunteerProfileResponse`）
/// 又出（`CreateOrderRequest` / 资料更新请求）。它们是**跨端共享的词表**：安卓或后台
/// 新增一个取值，iOS 这边即使自己的选择器里没有，也会在读订单详情时撞上。
/// 所以未知取值一律落 `.unknown`，且 `.unknown` **编码成 null** —— 决不把一个后端不认识的
/// 字符串再发回去，也不占用「无偏好」这个有明确语义的真实取值。
enum PacePreference: String, Codable, CaseIterable, Sendable, UnknownFallbackDecodable, UnknownFallbackCodable {
    case walkRun = "WALK_RUN"
    case easy = "EASY"
    case moderate = "MODERATE"
    case fast = "FAST"
    case noPreference = "NO_PREFERENCE"
    case unknown = "UNKNOWN"

    /// 刻意排除 `.unknown`：它不是用户能选的偏好，不该出现在任何选择器里。
    static var allCases: [PacePreference] {
        [.walkRun, .easy, .moderate, .fast, .noPreference]
    }

    /// 绑定到选择器时用：未知取值回落到「无偏好」，否则 SwiftUI 找不到匹配 tag 会渲染空白选项，
    /// VoiceOver 也就什么都读不出来。
    var selectable: PacePreference { self == .unknown ? .noPreference : self }

    var displayName: String {
        switch self {
        case .walkRun: return "走跑结合"
        case .easy: return "轻松"
        case .moderate: return "中等"
        case .fast: return "快速"
        case .noPreference: return "无偏好"
        case .unknown: return "无偏好"
        }
    }
}

/// 兜底策略同 `PacePreference`，原因也同：`OrderDetailResponse.routePreference` 在订单主干上。
enum RoutePreference: String, Codable, CaseIterable, Sendable, UnknownFallbackDecodable, UnknownFallbackCodable {
    case parkTrail = "PARK_TRAIL"
    case street = "STREET"
    case track = "TRACK"
    case noPreference = "NO_PREFERENCE"
    case unknown = "UNKNOWN"

    static var allCases: [RoutePreference] {
        [.parkTrail, .street, .track, .noPreference]
    }

    var selectable: RoutePreference { self == .unknown ? .noPreference : self }

    var displayName: String {
        switch self {
        case .parkTrail: return "公园步道"
        case .street: return "街道"
        case .track: return "跑道"
        case .noPreference: return "无偏好"
        case .unknown: return "无偏好"
        }
    }
}

// MARK: - Order Detail Response

struct OrderDetailResponse: Codable, Identifiable, Sendable {
    let orderId: Int64
    let status: RunOrderStatus
    let startAddress: String?
    let startLatitude: Double?
    let startLongitude: Double?
    /// 终点文字描述。`nil` = **用户未指定终点**，不是「原路返回起点」——
    /// 两者混淆会让志愿者去确认一个盲人从没说过的地点，所以 nil 时任何 UI 都不许提终点
    /// （后端 `api_spec.yaml:3535` 与 `websocket-protocol.md:429` 同一条口径）。
    let endAddress: String?
    /// 允许「有地址、无坐标」：用户说了地名但高德查不到时后端就是这么返回的。
    /// **起点没有这个宽容度**（起点无坐标就下不了单），别把两边的规则抄成一份。
    let endLatitude: Double?
    let endLongitude: Double?
    let plannedStart: String?
    let plannedEnd: String?
    let blindName: String?
    let blindPhone: String?
    let volunteerPhone: String?
    let acceptedAt: String?
    let createdAt: String?
    let expectedDurationMinutes: Int?
    let pacePreference: PacePreference?
    let routePreference: RoutePreference?
    let routeNotes: String?
    let hasGuideDogThisRun: Bool?
    let specialNotes: String?
    let visionLevel: String?
    let tetherPreference: String?
    let chatPreference: String?

    /// 已接单志愿者的用户 id。**未接单时为 nil。**
    ///
    /// 🚨 **用途只有一个：拿去调 `PUT /api/blind/favorite-volunteers/{volunteerId}` 收藏这位志愿者**
    /// （契约 `api_spec.yaml` 逐字如此）。不要拿它拼展示文案，也不要拿它拨号 ——
    /// 号码仍然只走 `volunteerPhone` 那条状态门。
    ///
    /// 「只在接单后下发」是**结构上成立**的，不靠客户端判状态：`PENDING_MATCH` /
    /// `PENDING_INTRO_CALL` / `REMATCHING` / `NO_VOLUNTEER` / `CANCELLED` 期后端的
    /// `order.volunteer` 本就是 nil（通话磨合期的候选人存在 `dispatchCurrentVolunteerId` 里，
    /// 刻意不从这里漏出去 —— 接单前给出稳定 id 等于给每个聊崩的候选人一个可长期持有的标识）。
    ///
    /// ⚠️ 声明成 `var` 而非 `let`，唯一原因是让编译器合成的 memberwise init 自动给它默认值 `nil`
    /// —— 全仓 18 个构造点（Mock 与用例）因此不必各加一行 `volunteerId: nil`。
    /// 同理下面的 `volunteerName`。加新字段时照这条，并且**一律加在末尾**：
    /// memberwise init 的参数顺序就是属性声明顺序，插在中间会让 18 个调用点全部编译不过。
    var volunteerId: Int64?

    /// 志愿者姓名，**后端已掩码**（`李*`），未接单时为 nil。
    ///
    /// 与 `volunteerPhone` 是两套相反的规则：**电话要么明文可拨要么 nil**（掩码号会被拼成
    /// `tel:` 拨成 `1381234` 这种可能真打给别人的号码），**姓名一律掩码** —— 姓名没有「拨得通」这回事，同 `blindName`。
    var volunteerName: String?

    /// 这位志愿者累计完成过多少单陪跑。**后端一直在发，客户端此前漏解码**
    /// （`api_spec.yaml` 的 `OrderDetailResponse` 有它，本结构体只取了 26 个字段中的 26/37）。
    ///
    /// 用途：首页深蓝卡与订单页陪跑员行的「陪跑 N 次」。这是盲人在见到人之前唯一能拿到的
    /// 经验凭据，而设计稿要的另外两项（引导绳经验年数、认证状态）后端根本没有这个字段 ——
    /// **没有就不显示，绝不填一个默认值**。印一个凭空生成的「已认证」是伪造信任标识，
    /// 与 `pointsDelta` 那个「nil 就返回 100」的兜底是同一类缺陷（commit `be4e030`）。
    ///
    /// 未接单时为 nil，与 `volunteerId` / `volunteerName` 同一个下发窗口。
    var volunteerTotalCompleted: Int?

    /// 配速区间（秒/公里），**与 `paceMaxSecondsPerKm` 成对出现或成对缺席**。
    ///
    /// 后端一直在发（`api_spec.yaml` 的 `OrderDetailResponse` 有这三项），客户端此前没解码。
    /// 接进来的理由是设计交付文档 v3 §5 的陪跑员端订单页要显示「跑多远 / 配速」——
    /// 而「中等」对一个人是 5'30"、对另一个是 7'00"，定性档位答不了「我跟不跟得下来」。
    ///
    /// `nil` = 用户没填。**不拿 `pacePreference` 反推一个区间**：那是编数字。
    /// 一律加在末尾，理由见上面 `volunteerId` 那段。
    var paceMinSecondsPerKm: Int?
    var paceMaxSecondsPerKm: Int?
    /// 本次计划里程（米）。`nil` = 用户没填 ⇒ 那一行整行不渲染。
    ///
    /// ⚠️ 与「志愿者到起点的距离」不是一回事，也与起终点直线距离不是一回事
    /// （后者绕圈跑时为 0）。这是「这一单要跑多远」。
    var plannedDistanceMeters: Int?

    /// 完赛实际里程（米）/ 实际耗时（秒）/ 实际平均配速（秒每公里）。
    /// 订单进 `COMPLETED` 时后端算一次落库（契约 `api_spec.yaml` 的 `OrderDetailResponse`，
    /// 迁移 `0022`），此前恒 `nil`。客户端此前没解码这三项。
    ///
    /// 🔴 **它们描述的是「这趟跑步」，不是「志愿服务时长」。** 后端算法是轨迹点首末时间差，
    /// 而志愿服务时长的口径是「志愿者点开始服务 → 订单完成」（`totalServiceMinutes` 的
    /// description 逐字如此），两者在集合点多站五分钟就会分叉。所以已完成页只拿它们说
    /// 「和李明跑了 X 公里，用时 Y」，**不换算成本次服务时长** —— 按单的服务时长后端没有，
    /// 已投 handoff。
    ///
    /// 三项各自可空且**不成组**：里程为 0 时配速为 null（除以 0 得不出配速，给 0 是假的）。
    /// 所以渲染要逐项判，不许「有一个就当三个都有」。
    ///
    /// 📌 `actualAvgPaceSecPerKm` 当前**没有渲染点**：已完成屏只说里程与用时，配速在
    /// 「查看跑步记录」那一页由轨迹统计自己算（`TrackStatsDto.avgPaceSecPerKm`）。
    /// 留着解码是为了它与另两项同源、下一个用到它的人不必再回来补 —— 不是漏接。
    var actualDistanceMeters: Int?
    var actualDurationSeconds: Int?
    var actualAvgPaceSecPerKm: Int?

    // MARK: 陪跑员订单页 v2（后端 2026-09-25/26，对接说明 `demo/docs/volunteer-order-page-v2-ios-handoff.md`）
    //
    // 🚨 **全部只对本单陪跑员下发、按状态下发，其余时候为 `null`**。盲人看自己的订单时恒为 `null`。
    // 时间字段都是无时区本地时间串，用 `backendTimestamp` 解析 —— 不要自己拿到达时间加 15。

    /// 陪跑员到出发点的估算路上时间（分钟）。与下面三个时刻**同进同出**：只在
    /// `SCHEDULED_CONFIRMED` / `PENDING_ACCEPT` 且陪跑员有过位置记录时下发。四个都是 `null` = 后端不编时刻，
    /// 页面要有「没有出发时间」的样子。
    var travelMinutes: Int?
    var suggestedDepartAt: String?
    /// 「该出发了」提醒推送的时刻（= 建议出发 − 5 分钟）。
    var departReminderAt: String?
    /// 主按钮「我出发了」亮起的时刻。早于它调 `en-route` 会 409 `DEPARTURE_TOO_EARLY`。
    var primaryActionUnlockAt: String?
    /// 出发中的预计到达。只在 `DRIVER_EN_ROUTE`、且出发后上报过位置时有值。
    var eta: EtaView?
    /// 汇合距离档位。只在 `DRIVER_ARRIVED` 时非 `null`。
    var meet: MeetView?
    /// 跑者是否已到出发点。**三态**：`nil` 时整个胶囊不出现、也不留空位，**不要当 `false` 念**。
    var runnerAtMeetingPoint: Bool?
    /// 最早可以「结束等待」的时刻。只在 `DRIVER_ARRIVED` 下发。
    var earliestEndWaitAt: String?
    /// `POST /start-service` 最早可调的时刻（后端 #307 ② / #546，默认开跑前 15 分钟）。早于它调一律
    /// 409 `SERVICE_START_TOO_EARLY`，契约要求「按钮该置灰、到点再亮」。**订单双方都有**，
    /// 只在已接单未开跑的四态下发，其余 `null`。`null` 时不锁按钮（由后端判）。
    var earliestServiceStartAt: String?
    /// 陪跑员**当前这一步**出发动作最早可调的时刻（后端 #546）：`SCHEDULED_CONFIRMED` 时管「确认还去」，
    /// `PENDING_ACCEPT` 时管「我出发了」。早于它一律 409 `DEPARTURE_TOO_EARLY`。只对本单陪跑员、只在这两态下发。
    /// 与 `primaryActionUnlockAt` 不是一回事：那个是「建议亮起」（考虑了路上时间），这个是「后端放行」。
    var earliestDepartureAt: String?
    /// 同意闸的宽限终点（= 开跑 + 15 分钟，后端 #546）。跑者还没按「开始跑步」时非空；
    /// 陪跑员从这一刻起可以单方面开始。⚠️ 契约：为 `null` **不能**推断跑者同意过（开跑后、终态也是 `null`）。
    var blindConfirmDeadlineAt: String?
    /// 查看者和这位跑者一起跑完过几单。**本单已完成则已包含本单**（完成页直接用，不 +1）。
    /// `0` = 第一次一起跑，`nil` = 没下发，两者说的话不同。
    var completedTogetherCount: Int?
    /// 跑者用自己的话写给陪跑员的引导偏好（≤80 字）。接单后才看得到。
    var guidePreferenceText: String?
    /// 约好后跑者留的一句话（≤40 字）。
    var messageToVolunteer: String?
    /// 跑步中的实时状态（DECISIONS-v2 V10/V14–V16）。只在 `IN_PROGRESS` 非空。
    /// ⚠️ 后端 BE-1/BE-2 未合并时是推定形状，见 `openspec/changes/archive/2026-09-27-add-running-rhythm-pause-and-help-panel/design.md`。
    var run: RunView?
    /// 接单后给对方的姓氏（V11）。只用于标题和短标签；整句用「跑者」「陪跑员」。
    var blindSurname: String?
    var volunteerSurname: String?

    // MARK: 见面安排单约成后写进订单的三项（后端 #755，2026-10-15）
    //
    // 两端订单页「约好」要显示。安排单改过的时间与集合点已直接写进 `plannedStart` / `startAddress` 等字段，不在这里。
    // `nil` = 没有约成过安排单 / 没填 / 未确认；订单结束 `app.intro-call.plan-retention-days` 天后后端清空。

    /// 具体在哪儿见（陪跑员写的，≤30 字）。
    var meetSpotNote: String?
    /// 跑者上衣颜色。开放枚举：认不出的值是 `.unknown`，那一行不念不显示，整张订单照常。
    var runnerTopColor: MeetupTopColor?
    /// 陪跑员上衣颜色。**换陪跑员（`REMATCHING`）后后端清空** —— 说的是走掉的那位。
    var volunteerTopColor: MeetupTopColor?

    /// 跑者在汇合态（`DRIVER_ARRIVED`）最早可以取消的时刻（后端 #682，iOS #395）。
    /// = 「这一次到达」与「计划开跑」中较晚的那个 + 后端配置的分钟数（默认 10）。**不要自己拿到达时间加。**
    ///
    /// 只对本单跑者、只在 `DRIVER_ARRIVED` 下发；后端关掉这条出口时也是 `null` ⇒ 汇合页不出现取消入口。
    /// 解码宽容：类型不对时当作缺席，不连累整张订单（`AGENTS.md` 硬约束）。判定在 `BlindArrivalCancelGate`。
    @LenientOptionalString var earliestBlindCancelAt: String? = nil

    /// 这一单的对方的用户 id（backend#916）。**只传给举报和拉黑**，判定走 `CounterpartSafetyGate`，
    /// 不拼文案、不拨号，也不用它有没有值判断别的事。收藏入口继续用 `volunteerId`，两者口径不同：
    /// 跑者端陪跑员取消后这里仍有值，而 `volunteerId` 是 `nil`。
    /// 解码宽容：它只决定一个入口出不出现，类型不对不连累整张订单。
    @LenientOptionalInt64 var counterpartUserId: Int64? = nil

    /// 时段单（#806，后端 #932）：`true` 时 `plannedStart`–`plannedEnd` 是盲人选的**时段**，不是准点；
    /// 准点由陪跑员通话后在见面安排单里填，成单后后端置回 `false`。缺键 / 类型不对一律当 `false`。
    @LenientOptionalBool var timeFlexible: Bool? = nil
    /// 时段单上盲人可选填的「想几点左右开始」。只作展示，不是约定时间。
    @LenientOptionalString var preferredStartTime: String? = nil

    // 结束前确认跑者安全（后端 #902，iOS #1016）。三个时刻都只认后端下发，客户端不拿请求时刻自己加分钟数。
    // 判定与文案在 `FinishSafetyConfirmation.swift`。闸关着时三项恒为 null。
    /// 陪跑员请求结束的时刻。非空 = 在等跑者确认安全；请求作废后回到 null。
    @LenientOptionalString var finishRequestedAt: String? = nil
    /// 陪跑员最早可以单方面结束的时刻。只下发给本单陪跑员。
    @LenientOptionalString var unilateralFinishOpensAt: String? = nil
    /// 完成后跑者的求助还挂在这一单上、走云端的截止时刻。只在 `COMPLETED` 下发给本单跑者。
    @LenientOptionalString var sosWindowEndsAt: String? = nil

    // 订单为什么结束、重新匹配的是哪种、最晚几点有结果（后端 #1045 / #905 / #949，iOS #1021）。一律加在末尾。
    /// 这一单为什么结束。只在 `COMPLETED` / `CANCELLED` / `NO_VOLUNTEER` 有值；旧单与不认识的值都按「原因不详」，
    /// 文案在 `BlindCloseReasonCopy`。陪跑员端另一张卡复用。
    @LenientOpenEnum var closeReason: OrderCloseReason? = nil
    /// 这一单是谁结束的。与 `closeReason` 同有同无。
    @LenientOpenEnum var closedBy: OrderClosedBy? = nil
    /// 当前这次重新匹配是不是陪跑员在**出发之后**退出的。只在 `REMATCHING` 且查看者是下单的跑者时有值。
    /// 有值时它说了算，盖过 iOS 本机记录（`BlindMidRunDepartureRecord`）；`nil` 才退回本机记录。
    @LenientOptionalBool var rematchedMidRun: Bool? = nil
    /// 匹配中最晚这一刻会有结果（上界不是预测，会随顺延变化）。只在 `PENDING_MATCH` / `REMATCHING` 有值。
    @LenientOptionalString var matchResultLatestAt: String? = nil

    var id: Int64 { orderId }

    func replacingStatus(with status: RunOrderStatus) -> OrderDetailResponse {
        OrderDetailResponse(
            orderId: orderId,
            status: status,
            startAddress: startAddress,
            startLatitude: startLatitude,
            startLongitude: startLongitude,
            // 终点三项必须原样带过去。漏掉不会报错，只会让终点在每一次状态轮询后
            // 静默消失 —— 志愿者详情页上一秒有「结束地点」下一秒没有，而没人会去查
            // 一个「本来就可能为空」的字段。回归用例
            // `blindRunTests.testReplacingStatusKeepsTheEndLocation`。
            endAddress: endAddress,
            endLatitude: endLatitude,
            endLongitude: endLongitude,
            plannedStart: plannedStart,
            plannedEnd: plannedEnd,
            blindName: blindName,
            blindPhone: blindPhone,
            volunteerPhone: volunteerPhone,
            acceptedAt: acceptedAt,
            createdAt: createdAt,
            expectedDurationMinutes: expectedDurationMinutes,
            pacePreference: pacePreference,
            routePreference: routePreference,
            routeNotes: routeNotes,
            hasGuideDogThisRun: hasGuideDogThisRun,
            specialNotes: specialNotes,
            visionLevel: visionLevel,
            tetherPreference: tetherPreference,
            chatPreference: chatPreference,
            // 与终点三项同一条理由：漏掉不会报错，只会让「把他设为固定搭档」那个按钮
            // 在每一次 5 秒轮询之后静默消失 —— 而没人会去查一个「本来就可能为空」的字段。
            volunteerId: volunteerId,
            volunteerName: volunteerName,
            // 同一条理由，而这一个的消失更难看出来：漏掉会让「陪跑 32 次」在每次 5 秒轮询
            // 之后静默变成不显示，卡片上少一行字而已 —— 没有任何报错，也没有空位。
            // 回归用例 `blindRunTests.testReplacingStatusKeepsTheVolunteerExperience`。
            volunteerTotalCompleted: volunteerTotalCompleted,
            paceMinSecondsPerKm: paceMinSecondsPerKm,
            paceMaxSecondsPerKm: paceMaxSecondsPerKm,
            plannedDistanceMeters: plannedDistanceMeters,
            // 同一条理由，而这三项的消失只在**已完成**那一屏可见：漏掉会让
            // 「和李明跑了 5.12 公里，用时 39 分 20 秒」在下一次轮询后退化成只剩「陪跑完成」。
            actualDistanceMeters: actualDistanceMeters,
            actualDurationSeconds: actualDurationSeconds,
            actualAvgPaceSecPerKm: actualAvgPaceSecPerKm,
            // 陪跑员订单页 v2 的十一项，同一条理由。它们按状态下发，旧状态的值带进新状态后
            // 由页面按状态忽略（例如 `DRIVER_ARRIVED` 不读 `eta`），不在这里清空 ——
            // 清空会让状态推送与重拉详情之间那几秒里整张头卡闪回「没有数据」。
            // 回归用例 `OrderDetailV2DecodingTests.testReplacingStatusKeepsTheV2Fields`。
            travelMinutes: travelMinutes,
            suggestedDepartAt: suggestedDepartAt,
            departReminderAt: departReminderAt,
            primaryActionUnlockAt: primaryActionUnlockAt,
            eta: eta,
            meet: meet,
            runnerAtMeetingPoint: runnerAtMeetingPoint,
            earliestEndWaitAt: earliestEndWaitAt,
            earliestServiceStartAt: earliestServiceStartAt,
            earliestDepartureAt: earliestDepartureAt,
            blindConfirmDeadlineAt: blindConfirmDeadlineAt,
            completedTogetherCount: completedTogetherCount,
            guidePreferenceText: guidePreferenceText,
            messageToVolunteer: messageToVolunteer,
            // 同一条理由：漏掉会让暂停态与节奏卡在每次状态推送后闪回「未暂停 / 没有节奏」。
            run: run,
            blindSurname: blindSurname, volunteerSurname: volunteerSurname,
            // 同一条理由：漏掉会让约好页的见面位置与颜色在每次 5 秒轮询后静默消失。
            meetSpotNote: meetSpotNote,
            runnerTopColor: runnerTopColor,
            volunteerTopColor: volunteerTopColor,
            // 同一条理由：漏掉会让汇合页的取消入口在状态推送与重拉之间那几秒里消失又出现。
            earliestBlindCancelAt: earliestBlindCancelAt,
            // 同一条理由：漏掉会让举报入口在每次状态推送后静默消失。
            counterpartUserId: counterpartUserId,
            // 同一条理由：漏掉会让跑者的确认按钮、陪跑员的单方面结束时刻在每次状态推送后消失。
            // 同一条理由：漏掉会让终态页的原因、重新匹配的提示在每次状态推送后静默消失。
            finishRequestedAt: finishRequestedAt, unilateralFinishOpensAt: unilateralFinishOpensAt, sosWindowEndsAt: sosWindowEndsAt, closeReason: closeReason, closedBy: closedBy, rematchedMidRun: rematchedMidRun, matchResultLatestAt: matchResultLatestAt
        )
    }
}

// MARK: - 宽容解码

/// 可空字符串字段的宽容解码：缺键、`null`、类型不对（数字、对象）一律得 `nil`，**不抛错**。
///
/// 合成的 `Decodable` 遇到类型不对会让整张 `OrderDetailResponse` 解码失败 ⇒ 订单页整屏空白。
/// 对一个只决定「某个入口出不出现」的字段，这个代价不成比例。调用方仍拿到 `String?`。
@propertyWrapper
nonisolated struct LenientOptionalString: Codable, Sendable, Equatable {
    var wrappedValue: String?

    init(wrappedValue: String?) {
        self.wrappedValue = wrappedValue
    }

    init(from decoder: Decoder) throws {
        wrappedValue = try? decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension KeyedDecodingContainer {
    /// 合成的解码对属性包装类型调的是 `decode` 而不是 `decodeIfPresent`，缺键会抛 `keyNotFound`。
    /// 这个重载让缺键与 `null` 都落到 `nil`。
    nonisolated func decode(_ type: LenientOptionalString.Type, forKey key: Key) throws -> LenientOptionalString {
        try decodeIfPresent(type, forKey: key) ?? LenientOptionalString(wrappedValue: nil)
    }

    nonisolated func decode(_ type: LenientOptionalInt64.Type, forKey key: Key) throws -> LenientOptionalInt64 {
        try decodeIfPresent(type, forKey: key) ?? LenientOptionalInt64(wrappedValue: nil)
    }

    nonisolated func decode(_ type: LenientOptionalBool.Type, forKey key: Key) throws -> LenientOptionalBool {
        try decodeIfPresent(type, forKey: key) ?? LenientOptionalBool(wrappedValue: nil)
    }
}

/// 可空布尔的宽容解码，规则同 `LenientOptionalString`。
@propertyWrapper
nonisolated struct LenientOptionalBool: Codable, Sendable, Equatable {
    var wrappedValue: Bool?

    init(wrappedValue: Bool?) {
        self.wrappedValue = wrappedValue
    }

    init(from decoder: Decoder) throws {
        wrappedValue = try? decoder.singleValueContainer().decode(Bool.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

/// 可空整数 id 的宽容解码，规则同 `LenientOptionalString`。
@propertyWrapper
nonisolated struct LenientOptionalInt64: Codable, Sendable, Equatable {
    var wrappedValue: Int64?

    init(wrappedValue: Int64?) {
        self.wrappedValue = wrappedValue
    }

    init(from decoder: Decoder) throws {
        wrappedValue = try? decoder.singleValueContainer().decode(Int64.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

// MARK: - 陪跑员订单页 v2 的嵌套对象

/// 出发中的预计到达（契约 `EtaView`，与 WS `ORDER_ETA_UPDATED` 的 `eta` 同形）。
///
/// 契约里五项都是 required，这里仍然**全部可选**：缺一项就让整张订单详情解码失败，
/// 表现是陪跑员订单页整页空白（`AGENTS.md` 硬约束：解码遇到意外不许整条崩）。
/// 页面把「`remainingMinutes` 为空」当作「还没有 ETA」处理，不编数字。
struct EtaView: Codable, Equatable, Sendable {
    /// 还要多少分钟到出发点（四舍五入）。
    var remainingMinutes: Int?
    /// 预计到达时刻（无时区本地时间串）。
    var arriveAt: String?
    /// 相对开跑时间：负数 = 早到，正数 = 晚到。
    var deltaVsStartMinutes: Int?
    /// 晚于开跑 > 3 分钟。**快迟到样式只认这一个字段**，客户端不自己拿 delta 判。
    var late: Bool?
    /// 引导绳位置，后端已夹在 [0.1, 0.85]，客户端画之前再夹一次。
    var progress: Double?
}

/// 汇合距离档位（契约 `MeetView`，与 WS `MEET_DISTANCE_BUCKET` 同形）。
struct MeetView: Codable, Equatable, Sendable {
    var distanceBucket: DistanceBucket
    /// 只在 `FAR` 时有值，1 位小数。
    var farDistanceKm: Double?
}

/// **响应向开放枚举**：不认识的值按 `UNKNOWN`（对接说明 §4）。缺省也按 `UNKNOWN`。
enum DistanceBucket: String, Codable, Equatable, Sendable {
    case within10 = "WITHIN_10"
    case within50 = "WITHIN_50"
    case within100 = "WITHIN_100"
    case far = "FAR"
    case unknown = "UNKNOWN"

    init(from decoder: Decoder) throws {
        let rawValue = try? decoder.singleValueContainer().decode(String.self)
        self = rawValue.flatMap(DistanceBucket.init(rawValue:)) ?? .unknown
    }
}

extension MeetView {
    private enum CodingKeys: String, CodingKey { case distanceBucket, farDistanceKm }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        distanceBucket = (try? container.decodeIfPresent(DistanceBucket.self, forKey: .distanceBucket)) ?? .unknown
        farDistanceKm = try? container.decodeIfPresent(Double.self, forKey: .farDistanceKm)
    }
}

/// `POST /api/orders/{id}/quick-message` 的 `code`。**请求向闭合枚举**。
/// `ARRIVED_AT_ENTRANCE` 后端保留兼容，v2 页面不再用（交付包 D6）。
enum QuickMessageCode: String, Codable, Sendable {
    case almostThere = "ALMOST_THERE"
    case waitFiveMinutes = "WAIT_5_MIN"

    var title: String {
        switch self {
        case .almostThere: return "我快到了"
        case .waitFiveMinutes: return "再等我 5 分钟"
        }
    }
}

struct QuickMessageRequest: Encodable, Sendable {
    let code: QuickMessageCode
}

/// `quick-message`、`ring-runner` 与 `ring-volunteer` 的响应。`delivered == false` = 推送没发出去，
/// 要提示「对方可能没收到」，不能当成功播报。
struct OrderNudgeResponse: Decodable, Sendable {
    let success: Bool?
    let orderId: Int64?
    /// 只有两个 ring 端点有：响到这一刻为止。之前按钮不可点。
    let ringingUntil: String?
    let delivered: Bool?
}

/// `POST /api/devices/live-activity-token` 与 `POST /api/devices/blind-live-activity-token`（同一个 schema）。
struct LiveActivityTokenRequest: Encodable, Sendable {
    let orderId: Int64
    let pushToken: String
}

/// `PUT /api/orders/{id}/runner-message`。契约 `maxLength: 40`，按 UTF-16 计。
struct RunnerMessageRequest: Codable, Sendable {
    let text: String

    static let maxLength = 40
}

struct RunnerMessageResponse: Decodable, Sendable {
    let messageToVolunteer: String?
}

// MARK: - Paginated Order Response

/// `GET /api/orders/mine` 的分页响应。契约里是 `PageOrderDetailResponse`（对象），
/// 这是本类型**唯一**的来源。
///
/// ⚠️ 解码**故意不留兜底**，这条是有事故背书的：这里曾有一个「宽容解码器」，
/// 依次试对象 / 裸数组 / 最后返空页，任何失败都不抛。
/// 结果是 `GET /api/orders/available`（真实形状是 `AvailableOrderResponse` 裸数组，
/// 元素没有 `status`，而 `OrderDetailResponse.status` 非可选）被解成**空列表且零报错**，
/// 从 2026-05-24 一直没人发现 —— 屏幕上是「暂无可用订单」，看起来完全正常。
///
/// 所以：`content` 缺失、元素缺必填字段、根节点不是对象，一律抛，让用户看见「加载失败」。
/// 这与「未知枚举值不许整条崩」不矛盾 —— 那条由 `RunOrderStatus.unknown` 一族承担，
/// 管的是**认识不了的取值**；这里管的是**根本没给的字段**，两者的安全方向相反。
/// 回归用例在 `OrderEnumLeniencyDecodingTests`。
struct PagedOrderResponse: Codable, Sendable {
    let content: [OrderDetailResponse]
    let totalElements: Int64?
    let totalPages: Int?
    let number: Int?
    let size: Int?
    let first: Bool?
    let last: Bool?
    let empty: Bool?

    private enum CodingKeys: String, CodingKey {
        case content, totalElements, totalPages, number, size, first, last, empty
    }

    init(content: [OrderDetailResponse], totalElements: Int64?, totalPages: Int?, number: Int?, size: Int?, first: Bool?, last: Bool?, empty: Bool?) {
        self.content = content
        self.totalElements = totalElements
        self.totalPages = totalPages
        self.number = number
        self.size = size
        self.first = first
        self.last = last
        self.empty = empty
    }
}

// MARK: - Available Orders

/// `GET /api/orders/available` 的元素。响应是**裸数组**，不是信封
/// （契约 `api_spec.yaml:3294-3315`）。
///
/// 🚩 **本 App 只为一件事调它：给邀请卡补齐「视力情况 / 引导方式 / 跑多久」。**
/// 「附近还没人接的」那条列表 UI 不在这一轮。
///
/// 为什么正在等我回复的那一单会出现在这个列表里（核实过，别重新推导）：
/// 派单期间订单状态**仍是 `PENDING_MATCH`**（后端 `DispatchService.java:1044-1052`
/// 只写 Redis 与 `dispatchCurrentVolunteerId`，不推进状态），而
/// `OrderQueryService.java:88-89` 的 `findByStatusIn(PENDING_MATCH, PENDING_ACCEPT, REMATCHING)`
/// **没有任何按 `dispatchCurrentVolunteerId` 排除的条件**。这一条已进 handoff 请后端确认成契约。
///
/// 🔴 **只解本轮真的要用的四项。** 多解一个字段就是多一处要跟着契约走的东西，
/// 而没有渲染点的字段坏了不会有任何东西报警。要用别的再加。
///
/// 两个枚举接成 `String?` 而不是枚举，与 `OrderDetailResponse.visionLevel` 同款：
/// 后端往枚举加值时整条不许崩（AGENTS.md 硬约束），展示层按 `rawValue` 转、认不出就
/// 落 `EscortNeed.confirmInPerson`。
struct AvailableOrderResponse: Codable, Sendable {
    let orderId: Int64
    let visionLevel: String?
    let tetherPreference: String?
    let expectedDurationMinutes: Int?
    /// 与 `WSNewOrder` 同口径的三项（后端 #306）。`var` 只为 memberwise init 给 nil 默认值。
    var chatPreference: String? = nil
    var routePreference: String? = nil
    var completedTogetherCount: Int? = nil
}

// MARK: - Order Create

/// 终点三元组打成一个值，**不许拆成三个平铺属性**。
///
/// 拆开的后果有先例：后端 `VoiceOrderService.Slots.fillFrom()` 的教训注释说的就是这个 ——
/// 地址三元组分别赋值会拼出「新地址 + 旧坐标」，读回念的是新地点、实际派到旧坐标，
/// 而盲人完全听不出来。打包成一个值之后，要换就整个换。
///
/// `latitude` / `longitude` 要么同在要么同缺：只带半个后端返 400「终点经纬度必须同时提供」。
/// 这个不变式由 `init` 守着，构造完就不可能坏。
struct BookingEndPlace: Equatable, Sendable {
    /// 完整地址。**下单与展示都用它**，一个字都不能少 —— 志愿者要靠门牌号找到人。
    let address: String
    /// 朗读形态（后端 `endAddressShort`），只有 POI 名。`nil` = 后端没给，念完整地址。
    ///
    /// **单独存一份而不是替换 `address`**：契约明确两者分工不同 ——
    /// 念的是名字（听得出对不对），下单带的是门牌号（走得到）。合并成一个字段就得二选一。
    private let shortAddress: String?
    let latitude: Double?
    let longitude: Double?

    /// 读回念这个。没有朗读形态时退回完整地址：念长一点总好过不念。
    var spokenAddress: String { shortAddress?.nilIfBlank ?? address }

    /// 半个坐标一律降级成「只有地名」，不是丢弃整个终点 ——
    /// 地名本身对志愿者仍有展示价值，而半个坐标没有任何意义。
    init(address: String, spokenAddress: String? = nil, latitude: Double?, longitude: Double?) {
        self.address = address
        self.shortAddress = spokenAddress
        if let latitude, let longitude {
            self.latitude = latitude
            self.longitude = longitude
        } else {
            self.latitude = nil
            self.longitude = nil
        }
    }

    /// 说了地名但高德查不到坐标。后端叫 `endAddressUnresolved`，
    /// 但判据在这边是**结构**而不是那个标志位 —— 同一事实有两个来源时只信结构。
    var isUnresolved: Bool { latitude == nil }
}

struct CreateOrderRequest: Codable, Sendable {
    let startLatitude: Double
    let startLongitude: Double
    let startAddress: String
    /// 终点三项全部可选，`nil` = 用户未指定。坐标只传一个会被后端 400 拦下 ——
    /// 构造请求时一律从 `BookingEndPlace` 取，别手拼三个字段。
    let endAddress: String?
    let endLatitude: Double?
    let endLongitude: Double?
    let plannedStartTime: String
    let plannedEndTime: String
    let expectedDurationMinutes: Int?
    let pacePreference: PacePreference?
    let routePreference: RoutePreference?
    let routeNotes: String?
    let hasGuideDogThisRun: Bool?
    let specialNotes: String?
    /// 时段单（#806）：`true` = 上面两个时间是盲人选的时段，准点电话里定。`nil` 不发这个键。
    var timeFlexible: Bool? = nil
    /// 时段内「想几点左右开始」，可不填。只在 `timeFlexible == true` 时发。
    var preferredStartTime: String? = nil
}

struct OrderResponse: Codable, Sendable {
    let id: Int64?
    let status: RunOrderStatus?
    let message: String?
    let success: Bool?
}

// MARK: - Order Respond

/// 不做未知值兜底：只出现在 `OrderRespondRequest`（**只出不进**），
/// 客户端自己产生取值，后端新增值不会经由解码打到这里。
enum OrderRespondAction: String, Codable, Sendable {
    case accept = "ACCEPT"
    case decline = "DECLINE"
    /// 「有意向，想先聊聊」—— 订单转 `PENDING_INTRO_CALL` 并锁给这位志愿者（后端迁移 `0031`）。
    ///
    /// ⚠️ **这不是接单**：后端 `order.volunteer` 仍是 null，聊崩了对志愿者也没有统计损失
    /// （`IntroCallService.markInterested` 的方法注释）。
    ///
    /// 🚨 陌生人直接发 `.accept` 会被后端 409 `INTRO_CALL_REQUIRED` 拦下
    /// （`DispatchService.java:264` 的守卫）。判据（这两人磨合成功过没有、时间够不够聊一轮）
    /// 全在后端，客户端一个都算不出来 —— 结论随派单推送下发，见
    /// `WSNewOrder.requiresIntroCall` / `.dispatchRespondAction`。**不许在客户端自己推算。**
    /// 详见 `VolunteerHomeViewModel.respondToDispatch` 上那段说明。
    case interested = "INTERESTED"
}

struct OrderRespondRequest: Codable, Sendable {
    let action: OrderRespondAction
}

// MARK: - Order Review

struct CreateReviewRequest: Codable, Sendable {
    let rating: Int
    let comment: String?
}

/// 三档评价（后端迁移 0055，契约 `ReviewResponse.level`）。**开放枚举**：契约明写
/// `anyOf enum | string`、“遇到未知值请按未知档位处理，别让整条响应解不出来”，
/// 所以未知取值落 `.unknown`，不抛。
enum ReviewLevel: String, Decodable, Sendable, Equatable, UnknownFallbackDecodable {
    case good = "GOOD"
    case ok = "OK"
    case problem = "PROBLEM"
    case unknown = "UNKNOWN"
}

/// `GET /api/orders/{id}/reviews` 的 `data`（后端 `dto/ReviewResponse.java`）。
/// `comment` / `createdAt` / `level` 契约里显式可空。
/// `rating` 也可空：三档评价里 `PROBLEM` 不折算分数，被评的志愿者读到 `PROBLEM` 那一单时
/// `level` 与 `rating` 都是 null（契约 :8326-8344）。
struct OrderReview: Decodable, Sendable, Equatable {
    let orderId: Int64?
    let rating: Int?
    let level: ReviewLevel?
    let comment: String?
    /// 后端 `LocalDateTime.toString()`，可能带小数秒。展示走 `String.displayDateTime`。
    let createdAt: String?

    /// 评价回读那一行的文案。有分数走原来的星数；没分数（`PROBLEM` / 读不到档位）按档位念，
    /// 都读不出来就只说「已评价过」—— 空白比一句笼统的话更糟。
    var summaryLine: String {
        if let rating { return "你给本次服务打了 \(rating) 星" }
        switch level {
        case .problem: return "你反馈了本次服务有问题"
        case .good: return "你评价本次服务很好"
        case .ok: return "你评价本次服务一般"
        case .unknown, nil: return "你已评价过本次服务"
        }
    }
}

/// `GET /api/orders/{id}/reviews` 的整个响应体：裸 `Map`，只有一个 `data` 键，
/// **不走 `ApiResponse` 信封**（`ReviewController.java:41-48`）。
/// 尚未评价时是 200 + `data: null`，不是 404 —— 这是正常业务状态，不是错误。
struct OrderReviewEnvelope: Decodable, Sendable, Equatable {
    let data: OrderReview?

    private enum CodingKeys: String, CodingKey { case data }

    /// 自定义 `init(from:)` 会顶掉合成的逐成员初始化器，而 `MockAPIClient` 需要直接构造它。
    init(data: OrderReview?) {
        self.data = data
    }

    /// 合成的 `Decodable` 在这里是错的，理由是 `APIPayloadDecoder` 的「信封优先」：
    /// 它会先拿 `APIEnvelopeResponse<OrderReviewEnvelope>` 去解，把内层的
    /// `{orderId, rating, ...}` 当成本类型解 —— 合成版对缺失的 `data` 键宽容，
    /// 于是**解得出来、值是 nil**，一条真实评价被静默吞成「无评价」。
    /// 要求 `data` 键必须存在，就让那条错误路径解不出来、退回裸解，两种响应体都落到正确分支。
    /// （`EmergencyActiveEnvelope` 用非可选 `success` 达到同一目的，那边有 `success` 可用，这边没有。）
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.data) else {
            throw DecodingError.keyNotFound(
                CodingKeys.data,
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "缺少 data 键，不是 GET /api/orders/{id}/reviews 的响应体"
                )
            )
        }
        data = try container.decodeIfPresent(OrderReview.self, forKey: .data)
    }
}

// MARK: - Order Status Log

/// `GET /api/orders/{id}/status-logs` 的一条记录（后端 `dto/OrderStatusLogResponse.java`）。
/// 响应体是**裸数组**，按 `changedAt` **倒序**（最新在前，`OrderStatusLogRepository:16`），客户端不再排序。
///
/// 可空性取自实体的列定义而不是 spec（spec 没写 `required`）：
/// `toStatus` / `changedAt` 是 `nullable = false`，`fromStatus`（首条无前序状态）与 `remark` 可空。
/// 未取用 `changedBy` —— 它是原始 userId，对用户没有展示价值。
struct OrderStatusLog: Decodable, Sendable, Equatable, Identifiable {
    let id: Int64
    let fromStatus: RunOrderStatus?
    let toStatus: RunOrderStatus
    let changedAt: String
    let remark: String?

    /// 这一条要念给用户听的话。
    ///
    /// 后端 12 处 `logStatusChange` 里有 11 处的 `remark` 就是可直接朗读的中文
    /// （「志愿者已出发」「服务完成」「匹配超时自动取消」…），且比 `toStatus.displayName` 更具体，
    /// 所以默认原样用。唯一的例外是取消那一条：它拼的是原始枚举
    /// （`OrderLifecycleService.java:260` 的 `"取消方=" + CancelledBy`），直接渲染会对盲人
    /// 念出「取消方=BLIND」。
    ///
    /// ponytail: 只翻译这一个已知前缀，后端再塞第二个机器串就会漏。上限已知，
    /// 升级路径是让后端把 `remark` 定成展示串或另给一个 reasonCode（已进 handoff 待确认）。
    var displayText: String {
        guard let remark = remark?.nilIfBlank else { return toStatus.displayName }
        guard remark.hasPrefix(Self.cancelledByPrefix) else { return remark }
        switch String(remark.dropFirst(Self.cancelledByPrefix.count)).trimmed {
        case "BLIND": return "你取消了订单"
        case "VOLUNTEER": return "陪跑员取消了订单"
        case "SYSTEM": return "系统自动取消了订单"
        default: return toStatus.displayName
        }
    }

    private static let cancelledByPrefix = "取消方="
}

// MARK: - Emergency

struct EmergencyTriggerRequest: Codable, Sendable {
    let orderId: Int64
    let gpsLat: Double?
    let gpsLng: Double?
    /// `true` = 走服务端倒计时：事件先落 `COUNTDOWN`，窗口内什么都不发，到点由服务端推成正式求助。
    /// nil / false = 立即触发。**时长不由客户端给**，照响应的 `countdownEndsAt` 播（后端 #388 ③）。
    var useCountdown: Bool? = nil
}

/// Structured success body of `POST /api/emergency/trigger`.
/// Shape taken from `demo/.../controller/EmergencyController.java:34-38`, which returns a bare
/// `Map` rather than the usual `ApiResponse` envelope — `URLSessionAPIClient` decodes it directly.
/// `api_spec.yaml:1024-1030` only declares `type: object`, so the controller is the contract.
struct EmergencyTriggerResponse: Codable, Sendable, Equatable {
    let success: Bool
    let eventId: Int64
    let status: String
    /// 服务端倒计时的截止时刻（用户看到的那个，不含服务端宽限）。null = 这次没有倒计时，已经发出。
    var countdownEndsAt: String? = nil

    var eventStatus: EmergencyEventStatus {
        EmergencyEventStatus(rawValue: status) ?? .unknown
    }
}

/// Mirrors backend `entity/EmergencyStatus.java`. `unknown` absorbs values added server-side later:
/// a status this client cannot name must never be presented as a rescue guarantee.
enum EmergencyEventStatus: String, Codable, Sendable, CaseIterable {
    case pending = "PENDING"
    case volunteerNotified = "VOLUNTEER_NOTIFIED"
    case volunteerConfirmed = "VOLUNTEER_CONFIRMED"
    case csHandling = "CS_HANDLING"
    case contactNotified = "CONTACT_NOTIFIED"
    case resolved = "RESOLVED"
    case falseAlarm = "FALSE_ALARM"
    /// 服务端倒计时中，求助**还没发出**（后端 PR #279）。
    case countdown = "COUNTDOWN"
    /// 倒计时内撤回，**从未发出**。与 `falseAlarm`（发出过、事后撤销）是两件事，文案必须分开。
    case cancelled = "CANCELLED"
    case unknown = "UNKNOWN"

    var isTerminal: Bool {
        self == .resolved || self == .falseAlarm || self == .cancelled
    }
}

/// `GET /api/emergency/active` —— **拿事件 id 和实时状态的唯一权威来源**。
///
/// WS 的 `EMERGENCY_*` 都走 `APP_NOTIFICATION` 信封、不带 `eventId`（`api_spec.yaml:1174-1176`），
/// 而 `POST /api/emergency/trigger` 的 `status` 只是触发那一刻的快照，之后的推进不回写。
/// 所以冷启动、重连、以及「我到底还有没有一条没结束的求助」都只能问这个端点。
/// `data` 为 `null` 表示当前没有未终态事件。原始坐标此处一律为 null，只给 `hasGpsLocation`。
struct EmergencyEventResponse: Codable, Sendable, Equatable {
    let id: Int64
    let orderId: Int64?
    /// 受助者（盲人）ID。⚠️ 不是触发者 —— 志愿者代触发时这里仍是盲人。
    let userId: Int64?
    /// **故意是 `String` 而不是 `EmergencyEventStatus`**，与 `EmergencyTriggerResponse.status` 同因：
    /// 可选枚举只对「字段缺失/为 null」宽容，对「值存在但不认识」会直接抛 `dataCorrupted`，
    /// 整个响应连带解不出。这里是 SOS 恢复的唯一通道，后端加一个状态值就让它静默失效
    /// （`refreshActiveEvent` 的 catch 会把异常吞掉），表现是「有进行中的求助但界面说没有」。
    /// 已用 `/tmp` 下的独立解码探针复现过这条崩法，不是假想。
    let status: String?
    let triggerType: String?
    let hasGpsLocation: Bool?
    /// 志愿者端冷启动恢复用：强提醒上那句「X 秒前」从这里起算，而不是从「刚打开 App」起算。
    var triggeredAt: String? = nil
    /// 非 null = 志愿者已经点过「我在他身边」。恢复时据此不再弹全屏。
    var volunteerConfirmedAt: String? = nil
    /// 倒计时截止时刻。重连 / 冷启动时恢复倒计时靠它（契约：`COUNTDOWN` 恢复必须用它）。
    var countdownEndsAt: String? = nil

    var eventStatus: EmergencyEventStatus {
        status.flatMap(EmergencyEventStatus.init(rawValue:)) ?? .unknown
    }

    /// 倒计时中，求助**还没发出**（后端 PR #279）。志愿者此时还没收到告警，恢复也不能替它弹。
    var isCountingDown: Bool { eventStatus == .countdown }
}

/// `GET /api/emergency/active` 的信封。**`success` 故意是非可选的**：`URLSessionAPIClient` 先试信封
/// 再试裸解码，只有当内层 `data` 解不出这个类型时才会退回外层，而「没有进行中的事件」时 `data` 就是
/// `null` —— 用非可选字段把内层解码逼失败，是这里能同时接住 `data: null` 和 `data: {...}` 的原因。
struct EmergencyActiveEnvelope: Codable, Sendable, Equatable {
    let success: Bool
    let data: EmergencyEventResponse?
}

/// `GET /api/orders/active` 的信封（盲人端冷启动 / 断线重连恢复）。
///
/// 写法与理由与上面的 `EmergencyActiveEnvelope` **完全相同**，不是复制粘贴的巧合：
/// 两个端点是后端刻意做成一对的（形状一致），`success` 非可选同样是靠它逼内层解码失败，
/// 才能同时接住「没有活跃订单」的 `data: null` 和有订单时的 `data: {...}`。
///
/// 存在的理由：此前盲人冷启动走 `GET /api/orders/mine`（分页历史，默认 `size=10`）再由客户端
/// 挑出活跃那条。那条路能跑，但依赖两条**没写进契约**的性质 —— 盲人同时只能有一条活跃订单、
/// 而且它一定落在 `createdAt` 倒序的前 10 条里。这个端点把「哪些状态算活着」交回服务端，
/// 后端加状态时客户端不必跟。
/// 不跟 `EmergencyActiveEnvelope` 一样加 `Equatable`：`OrderDetailResponse` 本身不是 Equatable，
/// 而为了一个信封给那个 30 多字段的 DTO 加合成实现，代价远大于收益。
struct ActiveOrderEnvelope: Codable, Sendable {
    let success: Bool
    let data: OrderDetailResponse?
}

/// `GET /api/orders/{id}/location/address` 的裸响应体（不走 `ApiResponse` 信封）。
///
/// 两端拿到的**都是盲人**的位置。后端恒返 200，三种结果共用这一个形状：
/// 有地址 / 只有坐标 / 什么都没有（`latitude == nil`）。坐标是 GCJ-02，只拿来念，不参与任何计算。
/// `degraded` 非可选：它是契约里唯一的 required 字段，缺了说明响应不是这个端点的。
struct OrderLocationAddressResponse: Codable, Sendable, Equatable {
    var formattedAddress: String? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    /// 坐标是几秒前上报的（0–30）。null = 不知道，**不当成 0**。
    var ageSeconds: Int? = nil
    let degraded: Bool
}

/// `PUT /api/emergency/{eventId}/cancel` 的裸响应体（`{success, eventId, status}`）。
/// 受助者本人撤销误触的唯一出口；志愿者没有撤销权（403 `EMERGENCY_VOLUNTEER_CANNOT_DISMISS`）。
struct EmergencyCancelResponse: Codable, Sendable, Equatable {
    let success: Bool
    let eventId: Int64?
    let status: String?
}

/// `PUT /api/emergency/{eventId}/volunteer-response?action=NEED_HELP` 的裸响应体。
///
/// 只有 `NEED_HELP` 一个可用取值：`FALSE_ALARM` 恒 403，枚举值留在后端 schema 里只因它仍是
/// `VolunteerAction` 的合法值（`api_spec.yaml:302-310`）。这里**故意不定义 falseAlarm**，
/// 让「志愿者端不做误触按钮」这条约束在类型层面就无法违反。
struct VolunteerEmergencyAcknowledgement: Codable, Sendable, Equatable {
    let success: Bool
    let eventId: Int64?
    let action: String?
}

// MARK: - Location Source

/// 不做未知值兜底：唯一持有者 `LocationPoint` 不是 `Codable`，取值全由客户端自己产生，
/// 不经网络解码。（`Codable` 只是历史遗留标注。）
enum LocationSource: String, Codable, Sendable {
    case deviceLocation = "device_location"
    case manual = "manual"
    case demoDefault = "demo_default"
}

// MARK: - Location (Internal helper for map display)

struct LocationPoint: Sendable {
    let latitude: Double
    let longitude: Double
    let addressText: String?
    let source: LocationSource

    init(latitude: Double, longitude: Double, addressText: String?, source: LocationSource = .deviceLocation) {
        self.latitude = latitude
        self.longitude = longitude
        self.addressText = addressText
        self.source = source
    }

    var displayAddress: String {
        addressText ?? "(\(String(format: "%.4f", latitude)), \(String(format: "%.4f", longitude)))"
    }
}

// MARK: - Blind Location

struct BlindLocationRequest: Codable, Sendable {
    let latitude: Double
    let longitude: Double
}

// MARK: - Volunteer Location Response

struct VolunteerLocationResponse: Codable, Sendable {
    let success: Bool
    let code: Int?
    let message: String?
    let data: VolunteerLocationData?
}

/// `GET /api/blind/volunteer-location` 的 `data`。五个键：
/// `lat` / `lng`（GCJ-02）、`orderId`、`status`、`updatedAt`（`api_spec.yaml:2352-2362`）。
///
/// 这个结构体上的两个字段都有过一次「看着在、实际从未生效」的历史，改动前先读注释：
/// `status` 曾因后端键名是 `orderStatus` 而恒为 nil，`updatedAt` 曾根本不存在。
/// 两个都在 2026-08-20（后端 `119c810`）对齐了。
struct VolunteerLocationData: Codable, Sendable {
    let orderId: Int64?
    /// 订单当前状态，与 `GET /api/orders/{id}` 同源，**同一时刻可能领先于**客户端上一次轮询到的值。
    ///
    /// 🔴 **不得用它否掉坐标** —— 契约原话「坐标是这个端点存在的唯一理由」。
    /// 2026-08-20 之前后端发的键叫 `orderStatus`，这个字段恒为 nil，那条比较从未真正执行过；
    /// 改名之后它会第一次生效，所以「保持原样」在那一刻等价于**新增一条会否掉坐标的分支**。
    let status: RunOrderStatus?
    /// 位置采样时刻，**epoch 毫秒**（与 WS `VOLUNTEER_LOCATION_UPDATE` 的 `timestamp` 同格式同来源）。
    ///
    /// ⚠️ 不是 ISO-8601 字符串。上一版这里是 `String?` + `ISO8601DateFormatter`，
    /// 而后端当时压根不发这个字段 —— 于是新鲜度闸恒 nil 恒 return，兜底 100% 静默失效。
    /// 拿它做判断必须**失败开放**（字段缺失就放行），理由见
    /// `BlindOrderStatusViewModel.volunteerFallbackCoordinate`。
    let updatedAt: Int64?
    let lat: Double?
    let lng: Double?

    var coordinateIsValid: Bool {
        guard let lat, let lng else { return false }
        return (-90...90).contains(lat) && (-180...180).contains(lng)
    }
}

/// `POST /api/orders/{id}/cancel` 的响应体（后端 #361）。**裸对象，不在 `{success, data}` 信封里**
/// （后端 `ResponseEntity.ok(new CancelOrderResponse(true, countedAsLateCancel))`）；
/// `APIPayloadDecoder` 先试信封、`data` 为空再裸解，所以照常解得出来。
///
/// 两个字段都收成可选：缺键时不该让「取消已经成功」这件事变成一个解码错误 ——
/// 那样陪跑员会听到「操作结果尚未确认」，而订单其实已经退掉了。
struct CancelOrderResponse: Codable, Sendable, Equatable {
    let success: Bool?
    /// 这次取消是否被记为一次「临时取消」。**以它为准**才能说「已记一次」，客户端不自己算。
    /// 只记不罚：文案里不许出现任何后果。盲人取消恒为 `false`。
    let countedAsLateCancel: Bool?
}
