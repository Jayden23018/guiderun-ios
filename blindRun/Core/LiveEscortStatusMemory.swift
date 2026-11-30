import Foundation

/// 陪跑会话「跑不跑」的判定，含后端新增、客户端不认识的状态（`.unknown`）怎么办（#609）。
///
/// 规则由架构师 2026-11-30 经负责人授权代定（OpenSpec `keep-escort-session-through-unknown-status`）：
/// **`.unknown` 对「跑不跑」没有发言权，沿用上一个已知状态的结论，并且有时间上限。**
/// - 会话已经在跑（上一个已知态 `runsLiveEscortSession`）时遇到 `.unknown`：继续跑，按上一个已知态跑
///   （例如跑步中仍是增强定位、仍记步数），不停也不拆。
/// - 会话没在跑时遇到 `.unknown`（包括这一单第一次就收到 `.unknown`）：不启动。
///
/// 为什么不是直接停（旧行为）：位置只报给我们自己的后端，后端认识这个新状态，
/// 转不转给对方由后端 `sharesLiveLocation()` 决定，所以多报一段的泄露面很小；
/// 静默停掉则让走散告警和求助定位直接失效，代价大得多。
/// 为什么不从 `.unknown` 起新会话：没有依据，它可能是一个还没开跑的新状态。
/// 先例：`isActiveForBlindRunner` 对 `.unknown` 判 true（宁可多显示）。
///
/// 纯值类型，不读时钟，`now` 由调用方传入，只为可测。
struct LiveEscortStatusMemory: Equatable {
    /// 后端在 `plannedEnd + 60 分钟` 把订单自动置成 COMPLETED（`EnvironmentConfig.defaultBookingDurationMinutes`
    /// 的注释，归档变更 `2026-11-05-surface-planned-end-and-overdue-alert` 的 D1）。过了这个点，
    /// 后端那边这一单不可能还在陪跑，所以 `.unknown` 最多沿用到这里。
    /// 后端改了这个配置客户端收不到：只影响 `.unknown` 这条兜底路径，最坏是提前停，可接受。
    static let unknownGraceAfterPlannedEnd: TimeInterval = 60 * 60

    /// 从第一次见到 `.unknown` 起算的上限，`plannedEnd` 缺失或解析不出时就靠它：
    /// 单次最长 300 分钟（后端 `APPOINTMENT_TOO_LONG`）+ 自动完成的 60 分钟。任何一趟合法的陪跑都不会比它长。
    static let unknownFallbackCap: TimeInterval = (300 + 60) * 60

    private(set) var orderID: Int64?
    private(set) var status: RunOrderStatus?
    /// 这一单最近一次收到的、客户端认识的状态。
    private(set) var lastKnownStatus: RunOrderStatus?
    /// 这一段连续 `.unknown` 从什么时候开始。收到已知态就清掉。
    private(set) var unknownSince: Date?
    private(set) var plannedEnd: Date?

    /// 记下一次权威状态。换单时整份重来：上一单的已知态不能替这一单作主。
    mutating func observe(orderID: Int64, status: RunOrderStatus, plannedEnd: String?, now: Date) {
        if self.orderID != orderID { self = LiveEscortStatusMemory() }
        self.orderID = orderID
        self.status = status
        // 只用新值覆盖：有的调用点不带结束时间（例如跑完时直接报 `.completed`），不能把已知的那个擦掉。
        if let parsed = plannedEnd?.nilIfBlank?.backendTimestamp { self.plannedEnd = parsed }
        if status == .unknown {
            if unknownSince == nil { unknownSince = now }
        } else {
            lastKnownStatus = status
            unknownSince = nil
        }
    }

    /// `.unknown` 最多沿用到什么时候。不在 `.unknown` 里时为 nil。
    var unknownDeadline: Date? {
        guard status == .unknown, let unknownSince else { return nil }
        let cap = unknownSince.addingTimeInterval(Self.unknownFallbackCap)
        guard let plannedEnd else { return cap }
        return min(cap, plannedEnd.addingTimeInterval(Self.unknownGraceAfterPlannedEnd))
    }

    /// 陪跑会话（推我方位置、收对方位置、走散告警）此刻该不该跑。
    func runsSession(now: Date) -> Bool {
        guard let status else { return false }
        guard status == .unknown else { return status.runsLiveEscortSession }
        guard lastKnownStatus?.runsLiveEscortSession == true, let unknownDeadline else { return false }
        return now < unknownDeadline
    }

    /// 会话按哪个状态跑。`.unknown` 在沿用期内取上一个已知态，其余原样返回。
    func sessionStatus(now: Date) -> RunOrderStatus? {
        guard status == .unknown, runsSession(now: now) else { return status }
        return lastKnownStatus
    }
}
