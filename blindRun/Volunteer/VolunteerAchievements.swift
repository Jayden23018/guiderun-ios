import Foundation

// MARK: - Contract

/// `GET /api/volunteer/achievements` 的响应。
///
/// ⚠️ **不套 `ApiResponse` 信封**（与同控制器的 `GET /api/volunteer/profile` 一致，
/// 但与 `GET /api/volunteer/dispatch-summary` **不同** —— 后者是套的。
/// `api_spec.yaml` 那条 description 逐字写着「别照抄解析代码」）。
///
/// 全部字段可选：这份响应喂的是一个低频只读页面，缺一个字段该少显示一行，
/// 而不是整页空白 —— 对志愿者是体验问题，但同一套解码习惯在盲人端就是事故。
struct VolunteerAchievementsResponse: Decodable, Sendable, Equatable {
    let totalCompleted: Int?
    let totalServiceMinutes: Int64?
    /// 累计里程，**米**（后端 `actualDistanceMeters` 之和）。契约里恒非 null、无数据为 0，
    /// 这里仍收成 optional（缺字段少显示，不让整页解码失败）。**取整成公里由客户端做**。
    /// 2026-08-14 之前完成的订单没有里程快照，会少算 —— 所以「有完成订单但这里是 0」是真实状态。
    let totalDistanceMeters: Int64?
    let avgRating: Double?
    let totalRatings: Int?

    /// **只含已解锁的勋章**（契约：「未解锁的不出现在列表里」）。
    ///
    /// 🔴 **不要按「全量 + unlocked 布尔」去理解它。** 后端 SPEC-D §D1.2 把这条列为整份
    /// SPEC 最容易出事的地方：真改成全量的话，已发版客户端不认识 `unlocked`，
    /// 会把七枚勋章一律当已解锁渲染，而 `openapi-diff` 只看到「加了两个可选字段」，判绿。
    let badges: [VolunteerBadgeDto]?

    /// 下一枚未解锁的勋章；**全部解锁时为 `null`**（后端 `9f8606d` 已上线）。
    ///
    /// 「下一枚」= 勋章**声明顺序**里第一枚未解锁的，不是「最接近达成的那枚」——
    /// 按达成率重排会让这个字段在两枚勋章之间反复横跳。
    let nextBadge: VolunteerNextBadgeDto?

    /// 国标星级。契约里**恒非 null**，未达一星时 `current = 0`（不是「没有星级数据」）。
    ///
    /// 这里仍收成 optional 并配本地兜底：少一个字段不该让整栏空白。
    /// 兜底算的是同一套公开国标门槛，与后端算出同一个数，不构成第二个真相源。
    let starLevel: VolunteerStarLevelDto?

    /// 服务端给了就用服务端的。走到 `derive` 说明契约承诺的「恒非 null」没兑现，
    /// 是防御路径不是常规路径。
    var resolvedStarLevel: VolunteerStarLevelDto {
        starLevel ?? VolunteerStarLevel.derive(totalServiceMinutes: totalServiceMinutes ?? 0)
    }

    var completedCount: Int { totalCompleted ?? 0 }

    /// 已解锁勋章。丢掉既没有 `code` 也没有 `name` 的条目：那种条目渲染出来是一个空格子，
    /// 对读屏用户则是一个没有内容的可聚焦元素。
    var unlockedBadges: [VolunteerBadgeDto] {
        (badges ?? []).filter { $0.identity != nil }
    }
}

/// 一枚已解锁的勋章。`code` 是**开放枚举** —— 遇到不认识的值照常显示 `name`，
/// 只是奖章退回「其他」那一类（`VolunteerBadgeFace(code:)`），绝不因此让整条响应解析失败
/// （AGENTS.md「未知枚举值不许整条崩」）。
struct VolunteerBadgeDto: Decodable, Sendable, Equatable, Identifiable {
    let code: String?
    let name: String?

    /// 去掉空白后的稳定标识。两个都缺时为 `nil`，该条目应被丢弃。
    var identity: String? {
        code?.nilIfBlank ?? name?.nilIfBlank
    }

    var id: String { identity ?? "" }

    var displayName: String { name?.nilIfBlank ?? code?.nilIfBlank ?? "未知勋章" }
}

/// 下一枚未解锁的勋章及其进度。
///
/// ⚠️ **`current` / `target` 的单位随 `code` 变，契约里没有 `unit` 字段。**
/// 后端的说法是：客户端本来就要按 `code` 选图标，顺带选量词是同一次查表。
///
/// | code | 单位 |
/// |---|---|
/// | `FIRST_RUN` / `RUNS_*` | 次 |
/// | `HOURS_10` / `HOURS_50` | **分钟**（不是小时）—— 展示前要换算 |
/// | `HIGH_RATED` | 条评价 |
/// | `STREAK_*` | 周 |
/// | `DISTANCE_*` | **米**（不是公里）—— 展示前要换算 |
/// | `PARTNERS_*` | 位 |
///
/// 🔴 **`HIGH_RATED` 的进度只反映「评价条数」一维。** 它是双条件（均分 ≥ 4.8 **且**
/// ≥ 10 条评价），进度条跟的是条数，所以会出现**进度条满格但勋章仍未解锁**
/// （20 条评价、均分 4.0）。因此这一栏的文案**一律不写「还差 N 就解锁」** ——
/// 只陈述已完成多少，不承诺达到分母就会解锁。
///
/// 满格却没解锁时卡在哪一维，由 `blockedBy` 单独说（#366）。
struct VolunteerNextBadgeDto: Decodable, Sendable, Equatable {
    let code: String?
    let name: String?
    let current: Int64?
    let target: Int64?

    /// 多条件勋章卡在哪一维（`RATING` / `RATINGS_COUNT`），单条件勋章为 null。
    ///
    /// 🔴 **开放枚举，按原始字符串收。** 解成严格的 Swift 枚举的话，后端加一个值就让
    /// **整份**成就响应解码失败 —— 首屏影响力区、徽章一排、成就页一起空白。
    /// 契约原话：「遇到不认识的值当 null 处理」。判定只走 `isBlockedByRating`。
    let blockedBy: String?

    /// 手写 init 只为给 `blockedBy` 一个默认值，既有调用点不用改。
    init(code: String?, name: String?, current: Int64?, target: Int64?, blockedBy: String? = nil) {
        self.code = code
        self.name = name
        self.current = current
        self.target = target
        self.blockedBy = blockedBy
    }

    /// 卡在评分上：进度条（评价条数）**可能已满格**，勋章却没解锁。
    ///
    /// 只认 `RATING`。`RATINGS_COUNT` 与进度条是同一维、进度本身已经在说了，
    /// 与 null、不认识的值一样按原样显示。
    ///
    /// ⚠️ 后端在评分与条数**都不够**时报的是 `RATING`（`VolunteerBadge.blockedBy`），
    /// 所以这时条数不一定满格 —— 文案只能**补**一句评分，不能把条数换掉。
    var isBlockedByRating: Bool { blockedBy == "RATING" }

    /// 卡在评分时补的那一句。
    ///
    /// 🔴 **不写阈值 4.8**：后端刻意不下发，抄进客户端会一改就漂移。
    /// **也不写「快解锁了」**：满格的进度条已经在暗示这句话了，正是要纠正的误会。
    static let ratingShortNote = "评分未达标"

    var displayName: String { name?.nilIfBlank ?? code?.nilIfBlank ?? "下一枚勋章" }

    /// 有没有一个**给人看的**名字。
    ///
    /// 🚩 **只认 `name`，不认 `code`。** `displayName` 的 `?? code` 那一档是给成就页兜底的，
    /// 但 `code` 是后端枚举（`HOURS_10` 这种），上屏就是一串英文 ——
    /// 本仓库在积分流水上已经定过这个口径（未知 `reason` 落「其他」，
    /// **不显示原始英文枚举值**，见 `PointTransactionResponse.reasonText`）。
    ///
    /// 两个字段契约里都没标 required；都空时 `displayName` 恰好等于栏目标题「下一枚勋章」，
    /// 拼出来是「下一枚勋章，下一枚勋章」。首页那张卡据此整行不画。
    var hasDisplayableName: Bool {
        name?.nilIfBlank != nil
    }

    /// 进度的量词与换算方式。未知 `code` 为 `nil` ——
    /// 契约要求此时**把整块进度条隐藏**，而不是拿一个猜的量词硬拼。
    enum ProgressUnit {
        /// 次。原值直接用。
        case runs
        /// 后端给的是**分钟**，展示成小时（向下取整，与 `currentHours` 同口径）。
        case minutes
        /// 条评价。
        case ratings
        /// 连续陪跑周数（任一搭档历史最长那一段，#1045）。原值直接用。
        case weeks
        /// 后端给的是**米**，展示成公里（#1045）。
        case meters
        /// 固定搭档人数（#1045）。原值直接用。
        case partners

        var suffix: String {
            switch self {
            case .runs: return "次"
            case .minutes: return "小时"
            case .ratings: return "条评价"
            case .weeks: return "周"
            case .meters: return "公里"
            case .partners: return "位"
            }
        }

        /// 原值换成上屏的数字。
        ///
        /// 分钟 → 小时向下取整，与 `currentHours` 同口径。
        /// 米 → 公里一位小数、整数去掉「.0」（负责人 2026-11-08 定的统一写法 `RunPlanFormat.kilometresValue`），
        /// 但**先向下截到 0.1 公里**：49 960 米四舍五入是「50」，会写出「50 / 50 公里」而勋章没解锁。
        func display(_ raw: Int64) -> String {
            switch self {
            case .minutes:
                return "\(raw / 60)"
            case .meters:
                let tenths = max(0, raw) / Self.metersPerTenthKilometre
                return RunPlanFormat.kilometresValue(Double(tenths) / 10)
            case .runs, .ratings, .weeks, .partners:
                return "\(raw)"
            }
        }

        private static let metersPerTenthKilometre: Int64 = 100
    }

    var progressUnit: ProgressUnit? {
        switch code {
        case "FIRST_RUN", "RUNS_10", "RUNS_50", "RUNS_100": return .runs
        case "HOURS_10", "HOURS_50": return .minutes
        case "HIGH_RATED": return .ratings
        case "STREAK_4W", "STREAK_12W", "STREAK_26W": return .weeks
        case "DISTANCE_50K", "DISTANCE_200K", "DISTANCE_500K": return .meters
        case "PARTNERS_1", "PARTNERS_3", "PARTNERS_5": return .partners
        default: return nil
        }
    }

    /// 只有单位已知、`target > 0` 且 `current` 可比时才画进度。
    /// 未知 `code` 或分母为 0 时整块隐藏 —— 不显示 `0/0`，也不拼一个猜的量词。
    var progressFraction: Double? {
        guard progressUnit != nil, let target, target > 0, let current, current >= 0 else { return nil }
        return min(1, Double(current) / Double(target))
    }

    /// **不写「还差 N 就解锁」** —— `HIGH_RATED` 满格也可能不解锁。
    /// 卡在评分时在条数后面补一句（理由见 `isBlockedByRating`）。成就页上屏与读屏都用这一句。
    var progressText: String? {
        guard let unit = progressUnit, let target, target > 0, let current, current >= 0 else {
            return nil
        }
        let count = "已完成 \(unit.display(current)) / \(unit.display(target)) \(unit.suffix)"
        return isBlockedByRating ? "\(count)，\(Self.ratingShortNote)" : count
    }
}

/// 国标星级。字段与后端 SPEC-D §D1.3 一致。
struct VolunteerStarLevelDto: Decodable, Sendable, Equatable {
    /// 0 = 未达一星，1...5。
    let current: Int?
    let currentHours: Int64?
    /// 下一星门槛（小时）；五星后为 `null`。
    let nextTarget: Int64?
}

// MARK: - 国标星级

/// 国家标准 **GB/T 40143—2021** 的志愿服务星级门槛（累计小时）。
///
/// **为什么这个能放在客户端算，而平台勋章的阈值不能：**
///
/// - 星级门槛是**公开的国家标准**，不随平台业务代码变。后端已发布 `starLevel`
///   （契约里恒非 null），这里只是字段缺失时的防御路径，两边算出同一个数，不构成漂移。
/// - 平台勋章的阈值住在后端 `VolunteerBadge.isUnlockedBy` 的穷举 switch 里，
///   那段代码的注释写着「要改阈值时改这里一行即可」—— 客户端镜像它必然漂移。
///   而且 `HIGH_RATED` 是「均分 ≥ 4.8 **且** 评价 ≥ 10 条」的双条件，
///   单一阈值根本表达不了。所以那一栏一律用 `nextBadge`，不本地编。
///
/// 这也是国标星级与平台勋章**必须分两栏**的原因：平台最高的时长勋章是 50 小时，
/// 够不着一星的 100 小时。合并展示会让志愿者以为拿了最高勋章就能去学校评星。
enum VolunteerStarLevel {
    /// 一到五星的门槛（小时）。
    static let hourThresholds: [Int64] = [100, 300, 600, 1000, 1500]

    static let maximumStar = hourThresholds.count

    static func derive(totalServiceMinutes: Int64) -> VolunteerStarLevelDto {
        // 向下取整：51 分钟不是 1 小时。少算而不是多算，与后端 `totalServiceMinutes`
        // 的口径注释同一个方向。
        let hours = max(0, totalServiceMinutes) / 60
        let current = hourThresholds.filter { hours >= $0 }.count
        return VolunteerStarLevelDto(
            current: current,
            currentHours: hours,
            nextTarget: current < hourThresholds.count ? hourThresholds[current] : nil
        )
    }
}

// MARK: - 文案

/// 成就页文案。
///
/// 🔴 **禁用「证明」「证书」「已认证」。** 可出具、可查验的志愿服务记录须经志愿服务信息系统
/// 出具（民政部令第 67 号），第三方平台的时长要有法律效力必须先与全国志愿服务信息系统完成
/// 数据对接 —— 我们没有。把这页写成一份凭据是违规的，不是措辞问题。
/// 守卫规则 `volunteer-hours-credential`（`scripts/hooks/guard.mjs`）拦这类措辞。
enum VolunteerAchievementsCopy {
    static let navigationTitle = "服务成就"

    static let starSectionTitle = "国标星级"
    static let starSectionStandard = "国家标准 GB/T 40143—2021"
    static let badgeSectionTitle = "平台勋章"

    /// 这一页是展示，不是凭据。**不出现「证明」「证书」「已认证」**，
    /// 同时要说清对外申报走哪条路，否则志愿者会以为在这里就办完了。
    static let disclaimer = "申报星级请到全国志愿服务信息系统办理。"

    static let badgeSectionEmpty = "还没有解锁的勋章。完成第一次陪跑服务就会解锁「首次陪跑」。"

    /// 平台勋章的进度来自后端 `nextBadge`；全部解锁时该字段为 null，这一段整条不显示。
    ///
    /// 🔴 标题**不带「还差…就解锁」**：`HIGH_RATED` 是双条件，进度条满格也可能没解锁，
    /// 那句话会变成一个我们兑现不了的承诺。
    static let nextBadgeSectionTitle = "下一枚勋章"

    static func starTitle(current: Int) -> String {
        guard current > 0 else { return "尚未达到一星" }
        let numerals = ["一", "二", "三", "四", "五"]
        let index = min(current, numerals.count) - 1
        return "\(numerals[index])星"
    }

    /// 进度那一行。**必须是真实文本节点**：进度条对 VoiceOver 是空的，
    /// 把「还差 58 小时」只画进进度条等于对读屏用户什么都没说。
    static func starProgressText(_ level: VolunteerStarLevelDto) -> String {
        let hours = max(0, level.currentHours ?? 0)
        guard let nextTarget = level.nextTarget, nextTarget > 0 else {
            return "累计 \(hours) 小时，已达最高星级。"
        }
        let remaining = max(0, nextTarget - hours)
        return "\(hours) / \(nextTarget) 小时 · 还差 \(remaining) 小时"
    }

    /// 星级栏合成一个 VoiceOver 焦点后的完整朗读文本。
    /// 标题、门槛、进度三样都在里面 —— 分开念会让用户听三遍同一件事，
    /// 但少念任何一样，「还差多少」就丢了。
    static func starAccessibilityLabel(_ level: VolunteerStarLevelDto) -> String {
        let current = max(0, level.current ?? 0)
        let hours = max(0, level.currentHours ?? 0)
        guard let nextTarget = level.nextTarget, nextTarget > 0 else {
            return "\(starSectionTitle)，\(starTitle(current: current))，累计 \(hours) 小时，已达最高星级。"
        }
        let remaining = max(0, nextTarget - hours)
        return "\(starSectionTitle)，\(starTitle(current: current))，累计 \(hours) 小时，还差 \(remaining) 小时到\(starTitle(current: min(current + 1, VolunteerStarLevel.maximumStar)))。"
    }

    static func badgeAccessibilityLabel(_ badge: VolunteerBadgeDto) -> String {
        "\(badge.displayName)，已解锁"
    }

    static func nextBadgeAccessibilityLabel(_ next: VolunteerNextBadgeDto) -> String {
        guard let progress = next.progressText else {
            return "\(nextBadgeSectionTitle)，\(next.displayName)"
        }
        return "\(nextBadgeSectionTitle)，\(next.displayName)，\(progress)"
    }
}

// MARK: - 主页只露 4 枚

/// 成就页主页最多露几枚勋章，其余收进二级页。
///
/// 抄 Strava：勋章全铺开会变成一片图标噪音，前几枚的意义随之被稀释。
/// 后端最多七枚（`VolunteerBadge` 七个值），所以二级页只在解锁 5 枚以上时才出现。
enum VolunteerBadgeWall {
    static let previewLimit = 4

    static func preview(_ badges: [VolunteerBadgeDto]) -> [VolunteerBadgeDto] {
        Array(badges.prefix(previewLimit))
    }

    static func hasMore(_ badges: [VolunteerBadgeDto]) -> Bool {
        badges.count > previewLimit
    }

    static func moreLinkTitle(_ badges: [VolunteerBadgeDto]) -> String {
        "查看全部 \(badges.count) 枚勋章"
    }
}
