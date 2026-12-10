import CoreLocation
import Foundation

// MARK: - 出发屏「陪跑员约 X 分钟到 · 离集合点约 X 米」（#1111）

// 负责人 2026-12-10 定（记忆 `run-map-live-decisions-20261210`）：
// - 分钟数与距离都是**到集合点**：分钟数取后端 `eta.remainingMinutes`（契约：直线估算，措辞带「约」），
//   客户端不自己算；距离是陪跑员位置到订单出发地点的直线距离，与锁屏卡、语音问答同一口径。
// - 自动播报「越近越密」：规则在 `VolunteerApproachAnnouncer`。

enum VolunteerApproachCopy {
    /// 两边都拿不到就是 `nil`，不编数字。
    static func clauses(minutes: Int?, meters: CLLocationDistance?) -> [String]? {
        // 不用 `map(minutesClause)`：传进去的闭包不在主线程隔离里，调这两个（默认主线程）方法会告警。
        var parts: [String] = []
        if let minutes { parts.append(minutesClause(minutes)) }
        if let meters { parts.append(distanceClause(meters)) }
        return parts.isEmpty ? nil : parts
    }

    /// 屏幕上那一行：「陪跑员约 8 分钟到 · 离集合点约 600 米」。只有距离时「陪跑员离集合点约 600 米」。
    static func screenLine(minutes: Int?, meters: CLLocationDistance?) -> String? {
        guard let parts = clauses(minutes: minutes, meters: meters) else { return nil }
        return "陪跑员" + parts.joined(separator: " · ")
    }

    /// 自动播报那一句。`almostThere` 时前面加「陪跑员快到了」（只加一次，由 `VolunteerApproachAnnouncer` 判）。
    static func spoken(minutes: Int?, meters: CLLocationDistance?, almostThere: Bool) -> String? {
        guard let parts = clauses(minutes: minutes, meters: meters) else { return nil }
        let body = parts.joined(separator: "，")
        return almostThere ? "陪跑员快到了，\(body)。" : "陪跑员\(body)。"
    }

    /// `0` 是后端四舍五入后不到半分钟。
    static func minutesClause(_ minutes: Int) -> String {
        minutes <= 0 ? "马上到" : "约 \(minutes) 分钟到"
    }

    static func distanceClause(_ meters: CLLocationDistance) -> String {
        "离集合点约 \(DistanceCalculator.formattedDistance(meters))"
    }
}

/// 陪跑员在路上（`DRIVER_EN_ROUTE`）时，盲人端什么时候自动念那一句。纯逻辑，时间由调用方传入（单测 `VolunteerApproachAnnouncerTests`）。
///
/// - 分钟数变了才念；两次至少隔 `minimumInterval`。
/// - 剩 `nearMinutes` 分钟以内不受间隔限制，第一次加「陪跑员快到了」。
/// - 进出发态那一刻只记基线、不念：状态句（`blindRunnerAnnouncement`）已经带了分钟数。
///   基线时还没有分钟数（后端要等陪跑员第一次上报才算），那么第一次拿到分钟数立刻念。
/// - 离开出发态就清空，下一单 / 下一次出发从头来。
struct VolunteerApproachAnnouncer {
    /// 两次自动播报的最小间隔。参照 Soundscape 报目的地距离每 60 秒一次、并且越近越密；
    /// 陪跑员通常十几分钟才到，2 分钟一句不至于盖住用户听车流（负责人 2026-12-10 选定）。
    static let minimumInterval: TimeInterval = 120
    /// 剩这么多分钟以内算「快到了」。
    static let nearMinutes = 2

    private var orderID: Int64?
    private var lastSpokenMinutes: Int?
    private var lastSpokenAt: Date?
    private var saidAlmostThere = false

    /// 这一刻要不要念、念什么。`nil` = 不念。每次订单或陪跑员位置变了都可以调，重复调不会重复念。
    mutating func next(
        orderID: Int64,
        status: RunOrderStatus,
        minutes: Int?,
        meters: CLLocationDistance?,
        now: Date
    ) -> String? {
        guard status == .driverEnRoute else {
            self = VolunteerApproachAnnouncer()
            return nil
        }
        if self.orderID != orderID {
            self = VolunteerApproachAnnouncer()
            self.orderID = orderID
            lastSpokenMinutes = minutes
            lastSpokenAt = now
            saidAlmostThere = minutes.map { $0 <= Self.nearMinutes } ?? false
            return nil
        }
        guard let minutes, minutes != lastSpokenMinutes else { return nil }
        let isNear = minutes <= Self.nearMinutes
        let intervalPassed = lastSpokenAt.map { now.timeIntervalSince($0) >= Self.minimumInterval } ?? true
        guard isNear || lastSpokenMinutes == nil || intervalPassed else { return nil }
        let almostThere = isNear && !saidAlmostThere
        if isNear { saidAlmostThere = true }
        lastSpokenMinutes = minutes
        lastSpokenAt = now
        return VolunteerApproachCopy.spoken(minutes: minutes, meters: meters, almostThere: almostThere)
    }
}
