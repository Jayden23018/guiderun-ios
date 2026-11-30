// 只依赖 Foundation —— 与 `VolunteerPoints.swift` / `VolunteerPointsView.swift`、
// `VolunteerAchievements.swift` / 成就页那两对同一个分法：模型与文案一个文件，视图另一个。
//
// 🚩 这个分法在本文件上还多一层作用：`hero` 的取舍是这张卡**唯一会出错、
// 且出错时没有任何运行时信号**的地方（空态选错了只是一张看起来正常的卡）。
// 不带 SwiftUI 就能单独编译，真机不在手边时也验得了。
import Foundation

// MARK: - 展示口径

/// 首页「我的贡献」卡要显示的东西。
///
/// 抽成值类型而不是把逻辑写进 view：这张卡的取舍全在「显示哪个数当主角」上，
/// 而那是**唯一会出错、且出错时没有任何运行时信号**的部分 —— 空态选错了只是
/// 一张看起来正常的卡，谁都不会报障。写成纯函数才有可以验红的测试面。
///
/// 🔴 **这里没有积分，是决策不是遗漏。** `VolunteerNextBadgeDto` 的 `HOURS_10` /
/// `HOURS_50` 两个 code 展示的是**服务时长**（`VolunteerAchievements.swift` 的单位表），
/// 也就是说这张卡**有时候**会显示时长。积分与志愿服务时长「刻意分两屏」的理由
/// 逐字写在 `VolunteerPoints.swift` 顶部与 `VolunteerOrderFlowViews` 的设置页注释里
/// （中央网信办 2026-06-19 通知第 2 条）。把积分加进来就会**随数据**与时长同屏相邻，
/// 而那正是两屏分法要防的事 —— 且它时有时无，一次手测很可能撞不上。
struct VolunteerHomeIncentiveSummary: Equatable {
    /// 有几位跑者把我设为固定搭档。
    let favoritedByCount: Int

    /// 下一枚未解锁的勋章。七枚全解锁时后端返 null。
    let nextBadge: VolunteerNextBadgeDto?

    /// 最强的那条火花（后端已按 `currentWeeks` 倒序，取第一条）。
    /// 火花开关 `app.incentive.streak.enabled` 关着时恒为 nil。
    let streak: PartnerStreakDisplay?

    /// 火花那一对的对方姓名（后端已掩码）。
    let streakPartnerName: String?

    /// 火花那一对最近记上的那一周（ISO 周字符串 `2026-W45`，不是日期）。
    /// 跑步数据页的「本周记上没有」读它 —— 与首页卡同一条火花，不在数据页重拉（#710）。
    let streakLastCreditedWeek: String?

    /// `GET /api/volunteer/achievements` 的整份响应。
    ///
    /// 🚩 **它和上面的 `nextBadge` 不是重复字段。** `nextBadge` 是这份口径类型原本就有的
    /// 勋章判定输入（`hero` / `showsBadgeRow` 都读它）；`achievements` 是「我」首屏
    /// 新要的那几个数（`totalCompleted` / `totalServiceMinutes` / `avgRating` /
    /// `totalRatings` / `badges` / `starLevel`）。
    ///
    /// 可选且默认 nil：这一条失败时首屏只是少画影响力区，固定搭档和火花照常显示 ——
    /// 与本类型「一条失败只少显示一行」的既有语义一致。
    let achievements: VolunteerAchievementsResponse?

    /// 手写 init 而不是用合成的 memberwise：把 `achievements` 放在最后并给默认值，
    /// 让只关心勋章/搭档/火花的既有调用点（`IncentiveAdoptionHomeCardTests` 里 8 处）一个字都不用改。
    init(
        favoritedByCount: Int,
        nextBadge: VolunteerNextBadgeDto?,
        streak: PartnerStreakDisplay?,
        streakPartnerName: String?,
        streakLastCreditedWeek: String? = nil,
        achievements: VolunteerAchievementsResponse? = nil
    ) {
        self.favoritedByCount = favoritedByCount
        self.nextBadge = nextBadge
        self.streak = streak
        self.streakPartnerName = streakPartnerName
        self.streakLastCreditedWeek = streakLastCreditedWeek
        self.achievements = achievements
    }

    /// 卡上那个最大的数字。
    ///
    /// 🚩 **顺序是「关系优先于进度」，不是随手排的**：被别人选中是他人给的正反馈，
    /// 勋章进度是平台给的跑步机。调研（`volunteer-home-incentive-layer-20260914.md` §3.4）
    /// 的判据是「一屏只强调一个主指标，同等强调多个等于没强调」。
    ///
    /// 🚩 **0 位搭档时不显示「0 位跑者把你设为固定搭档」** —— 新人第一天打开 App
    /// 看到的第一个数字是 0，那是负激励。这种情况下让位给勋章进度（他的第一枚是
    /// 「首次陪跑」，天然就是「下一步差多少」）。
    enum Hero: Equatable {
        case partners(count: Int)
        /// `current` / `target` 是换算好的上屏数字（分钟已换成小时、米已换成公里，见 `ProgressUnit.display`）。
        case badgeProgress(current: String, target: String, suffix: String, badgeName: String)
    }

    var hero: Hero? {
        if favoritedByCount > 0 {
            return .partners(count: favoritedByCount)
        }
        // 未知 `code` 的勋章拿不到量词，契约要求整块进度隐藏 —— 那就更不能拿它当主角。
        // 卡在评分时也不当主角：主角只有一个大分数，满格的「10 / 10」正是要纠正的误会；
        // 让给下面那一行，那一行会补「评分还差一点」（#366）。
        if let nextBadge,
           !nextBadge.isBlockedByRating,
           let unit = nextBadge.progressUnit,
           let target = nextBadge.target, target > 0,
           let current = nextBadge.current, current >= 0 {
            return .badgeProgress(
                current: unit.display(current),
                target: unit.display(target),
                suffix: unit.suffix,
                badgeName: nextBadge.displayName
            )
        }
        return nil
    }

    /// 三块内容一块都拿不到时才整张卡不渲染，不留一个写着 0 的空壳。
    ///
    /// 🚩 **判据不能只看 `hero`。** 「有火花但没被收藏」是契约里明确存在的一档
    /// （火花由订单结算、与收藏无关，见 `PartnerRowMerge` 顶部），叠上
    /// 「勋章全解锁 / 勋章 code 是未知值 / achievements 那条请求失败」中任意一种，
    /// 就会出现 `hero == nil` 而 `streak != nil` —— 只看 `hero` 的话，
    /// 一条**已经成功取回**的关系数据会被整张卡一起静默丢掉。
    var isRenderable: Bool { hero != nil || streak != nil || showsBadgeRow }

    /// 勋章那一段要不要单独画一行。
    ///
    /// 主角已经是勋章进度时**不再重复画** —— 同一个数在一张卡上出现两次，
    /// 读屏用户会听两遍。
    ///
    /// 🚩 拿不到**给人看的名字**时整行不画（判据见 `hasDisplayableName`）：
    /// 后端没发 `name` 时 `displayName` 会退到 `code`（一串英文枚举）或
    /// 「下一枚勋章」（与栏目标题撞车，念出来是「下一枚勋章，下一枚勋章」）。
    /// 两个字段契约里都没标 required，所以这不是假想情况。
    var showsBadgeRow: Bool {
        guard let nextBadge, nextBadge.hasDisplayableName else { return false }
        if case .badgeProgress = hero { return false }
        return true
    }
}

// MARK: - 文案

/// 首页激励卡的文案。
///
/// 🔴 **只陈述已经做到了什么，不催促。** 不得出现「还差 N 单就…」「今天再跑一单」
/// 这类句式，也不得在志愿者关掉「可服务」开关时弹任何挽留 ——
/// 依据是 Motivation Crowding Theory（Frey & Jegen 2001）：外在激励被感知为
/// **controlling** 时会挤出内在动机，被感知为 **supportive** 时才叠加。
/// 我们的志愿者是**无偿**的，即纯内在动机人群，落在挤出风险最高的一侧。
/// Uber 在司机点下线时弹当日目标挽留的做法被 NYT 点名、在 gig 平台设计分类法里
/// 归入 dark pattern（「Moving Targets」）。详见
/// `docs/research/volunteer-home-incentive-layer-20260914.md` §3。
///
/// 🔴 **不得把服务时长折算成金额。** 志愿者管理平台的通行做法是按 Independent Sector
/// 的费率折算成美元展示，我们不能 —— 中央网信办 2026-06-19 通知第 2 条。
enum VolunteerHomeIncentiveCopy {
    static let sectionTitle = "我的贡献"

    static let partnersCaption = "位跑者把你设为固定搭档"

    static let achievementsLinkTitle = "查看服务成就"

    static let achievementsLinkHint = "查看已完成的服务次数、累计时长、国标星级和平台勋章"

    /// 勋章那一行的前缀。
    ///
    /// 🔴 **不写「还差 N 就解锁」** —— `HIGH_RATED` 是「均分 ≥ 4.8 **且** ≥ 10 条评价」
    /// 的双条件，进度条满格也可能没解锁，那句话会变成我们兑现不了的承诺
    /// （理由逐字在 `VolunteerNextBadgeDto` 与 `VolunteerAchievementsCopy` 顶部）。
    static let nextBadgePrefix = "下一枚勋章"

    /// 加载中。**不写「敬请期待」这类会兑现的暗示**（守卫规则 `placeholder-promise`）。
    static let loading = "正在读取你的服务记录。"

    /// 🔴 失败要说人话并给去处。此前失败是完全静默的 —— 那让「加载失败」
    /// 与「这个功能不存在」在屏幕上完全一样，2026-09-14 真机排查因此绕了一大圈。
    static let loadFailure = "服务记录加载失败。"

    static let retry = "重新加载"

    static func partnersSpoken(_ count: Int) -> String {
        "有 \(count) \(partnersCaption)"
    }

    static func badgeProgressSpoken(badgeName: String, current: String, target: String, suffix: String) -> String {
        "\(nextBadgePrefix)，\(badgeName)，已完成 \(current) / \(target) \(suffix)"
    }

    /// 整张卡合成一个 VoiceOver 焦点后念的那句话。
    ///
    /// 合成的理由：主数字和它的说明是同一件事的两种说法，
    /// 分开念会让读屏用户为一张卡划四五次、并听两遍同一个数。
    ///
    /// ⚠️ 「查看服务成就」按钮**不在**这句话里，它是 combine 之外的兄弟节点 ——
    /// 塞进合成元素里 VoiceOver 就点不到它了（同 `VolunteerDispatchSummaryCard`
    /// 的「去培训」按钮踩过的那个坑）。
    static func accessibilityLabel(_ summary: VolunteerHomeIncentiveSummary) -> String {
        var parts = [sectionTitle]

        switch summary.hero {
        case .partners(let count):
            parts.append(partnersSpoken(count))
        case .badgeProgress(let current, let target, let suffix, let badgeName):
            parts.append(badgeProgressSpoken(
                badgeName: badgeName,
                current: current,
                target: target,
                suffix: suffix
            ))
        case nil:
            break
        }

        if let streak = summary.streak {
            let partner = summary.streakPartnerName?.nilIfBlank ?? PartnerStreakCopy.unknownBlindName
            parts.append(streak.headline(partner: partner))
            parts.append(streak.progressText)
        }

        if summary.showsBadgeRow,
           let next = summary.nextBadge {
            if let progress = next.progressText {
                parts.append("\(nextBadgePrefix)，\(next.displayName)，\(progress)")
            } else {
                parts.append("\(nextBadgePrefix)，\(next.displayName)")
            }
        }

        return parts.joined(separator: "。") + "。"
    }
}
