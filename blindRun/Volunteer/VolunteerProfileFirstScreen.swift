// 志愿者「我」首屏的展示口径与文案。
//
// 只 import Foundation —— 与 `VolunteerHomeIncentive.swift` / `VolunteerAchievements.swift`
// 同一个分法：这一屏**唯一会出错、且出错时没有任何运行时信号**的部分全在取舍上
// （新人看到「0 次陪跑」、徽章一排少一格、评分没有时念出「破折号破折号」），
// 那种缺陷渲染出来只是「一张看起来正常的页面」，谁都不会报障。写成纯函数才有可以验红的测试面。
//
// 设计稿 `docs/ui/mockups/volunteer-profile-first-screen-20260914/01-final-screen.html`，
// 外部依据 `docs/research/volunteer-profile-first-screen-20260914.md`。
import Foundation

// MARK: - 主指标

/// 首屏那个 3× 于其他数字的主指标。
///
/// 🔴 **`totalCompleted == 0` 时不显示「0 次陪跑」。**
/// 新人第一天打开 App，一屏上最大、最粗、最显眼的那个数字是 0 —— 那是负激励，
/// 而这一屏存在的理由恰恰是正反馈。
///
/// 这条判据本仓库已经定过一次：`VolunteerHomeIncentiveSummary.hero` 对「0 位固定搭档」
/// 做的是同一件事（`VolunteerHomeIncentive.swift:43`），只是那时让位给勋章进度。
/// 这里换成一句邀请语，因为主指标这一格没有别的东西可以顶上。
///
/// ⛔ 邀请语**不带压力句式**：不写「还差 1 单就解锁首枚勋章」「今天就开始吧」——
/// Motivation Crowding（`docs/research/volunteer-home-incentive-layer-20260914.md` §3.2），
/// 我们的志愿者是无偿的，落在挤出风险最高的一侧。
///
/// 已完成时主指标**优先是陪伴时长**（后端 `totalServiceMinutes`）。
/// 2026-10-03 负责人按志愿者试用反馈从公里改成时长（替代 #269 的公里主指标）：
/// 志愿者在乎的是「陪了别人多久」，不是自己跑了多远；公里退到三列统计第一格。
/// 2026-10-06 负责人拍板（#351，安卓 #196 同步）：写成「X 小时 Y 分钟」，不足 1 小时只写分钟，
/// 整点只写小时 —— 此前按整小时向下取整，服务 4 分钟的人看到的是次数、服务 119 分钟的看到「1 小时」。
/// 🔴 时长为 0（或缺字段）才回落到次数，**不显示「0 分钟」/「0 小时」** —— 最大最粗的 0 是负激励。
enum VolunteerProfileHeadline: Equatable {
    case newcomer
    /// `minutes` 为 `nil` = 时长为 0（或缺字段），主指标用次数。
    case completed(count: Int, minutes: Int64?)

    static func resolve(totalCompleted: Int?, totalServiceMinutes: Int64?) -> VolunteerProfileHeadline {
        guard let totalCompleted, totalCompleted > 0 else { return .newcomer }
        let minutes = max(0, totalServiceMinutes ?? 0)
        return .completed(count: totalCompleted, minutes: minutes > 0 ? minutes : nil)
    }

    /// 新人态下**整个影响力区（3 列统计 + 星级进度）都不画**。
    ///
    /// 不是为了省地方：那三个数字此刻全是 0 / `--` / 0 小时，而「一屏只强调一个主指标」
    /// 的反面不是「强调多个」，是「把一排 0 摆出来」。星级同理 —— 一星门槛是 100 小时，
    /// 新人看到「0 / 100 小时 · 还差 100 小时」得到的信息是「你离得很远」。
    var showsImpactSections: Bool {
        if case .completed = self { return true }
        return false
    }
}

// MARK: - 统计格

/// 首页半宽卡的取值（`VolunteerHomeHalfCard`）。改版前是主指标下面那一行三格。
///
/// `spoken` 与视觉分开，因为视觉上的占位符号从来不是给耳朵用的：
/// 没有评价时屏幕上是 `--`，念出来必须是「还没有收到评价」而不是「破折号破折号」
/// （成就页为这条被无障碍审计判过 `Label not human-readable`，
/// `VolunteerOrderFlowViews.swift:1979-1986` 是既有范例）。
struct VolunteerProfileStat: Equatable, Identifiable {
    /// 大字号那部分，只有数字。
    let value: String
    /// 紧跟在数字后面的小号量词；没有量词时为 `nil`（评分那格）。
    let unit: String?
    /// 数字下面那行小灰字。
    let caption: String
    let spoken: String

    var id: String { caption }
}

enum VolunteerProfileStats {
    /// 🔴 0 位时显示 `--` 而不是「0 位」—— 与 `VolunteerHomeIncentiveSummary.hero`
    /// 「0 位搭档不上屏」同一条判据（`VolunteerHomeIncentive.swift:70`）。
    static func partners(_ count: Int) -> VolunteerProfileStat {
        let safe = max(0, count)
        guard safe > 0 else {
            return VolunteerProfileStat(
                value: VolunteerProfileCopy.ratingPlaceholder,
                unit: nil,
                caption: VolunteerProfileCopy.partnersCaption,
                spoken: VolunteerProfileCopy.partnersSpokenWhenEmpty
            )
        }
        return VolunteerProfileStat(
            value: "\(safe)",
            unit: VolunteerProfileCopy.partnersUnit,
            caption: VolunteerProfileCopy.partnersCaption,
            // 播报复用既有那句完整的话（「有 8 位跑者把你设为固定搭档」）——
            // 视觉上「8 位 / 固定搭档」够了，听觉上「固定搭档 8 位」说不清是谁选了谁。
            spoken: VolunteerHomeIncentiveCopy.partnersSpoken(safe)
        )
    }

    /// 没有评价时显示 `--` 而不是编一个数（同成就页）。
    /// 副标题里的条数在 `avgRating == nil` 时**整段不出现** —— 「4.9 · 32 条」有意义，
    /// 「-- · 0 条」只是两个占位符并排。
    static func rating(average: Double?, total: Int?) -> VolunteerProfileStat {
        guard let average else {
            return VolunteerProfileStat(
                value: VolunteerProfileCopy.ratingPlaceholder,
                unit: nil,
                caption: VolunteerProfileCopy.ratingCaption,
                spoken: VolunteerProfileCopy.ratingSpokenWhenEmpty
            )
        }
        let value = String(format: "%.1f", average)
        let count = max(0, total ?? 0)
        let caption = count > 0
            ? "\(VolunteerProfileCopy.ratingCaption) · \(count) \(VolunteerProfileCopy.ratingCountUnit)"
            : VolunteerProfileCopy.ratingCaption
        return VolunteerProfileStat(
            value: value,
            unit: nil,
            caption: caption,
            spoken: count > 0
                ? "\(VolunteerProfileCopy.ratingCaption) \(value)，共 \(count) \(VolunteerProfileCopy.ratingCountUnit)"
                : "\(VolunteerProfileCopy.ratingCaption) \(value)"
        )
    }
}

// MARK: - 徽章一排

/// 首屏那一排徽章。**只放一排，其余进成就页**（Strava Overview 的 Trophies 行 + `View more`，
/// 调研 §1.2 S8）—— 徽章铺满首屏会变成一片图标噪音，前几枚的意义随之被稀释。
enum VolunteerProfileBadgeRow {
    /// 一排四格。与成就页 `VolunteerBadgeWall.previewLimit` 的 4 是同一个视觉密度，
    /// 但这里最后一格**可能**让给「下一枚」的虚线圈，所以不能直接复用那个常量。
    static let cellCount = 4

    enum Cell: Equatable, Identifiable {
        /// 已解锁。
        case unlocked(VolunteerBadgeDto)
        /// 下一枚未解锁的，画成虚线圈 + 进度（「夜跑守护 3/5」）。
        case next(VolunteerNextBadgeDto)

        var id: String {
            switch self {
            case .unlocked(let badge): return "unlocked-\(badge.id)"
            case .next(let badge): return "next-\(badge.displayName)"
            }
        }
    }

    /// 已解锁的排前面，末位留给「下一枚」。
    ///
    /// 🚩 **「下一枚」只在拿得到给人看的名字时才占那一格**（`hasDisplayableName`）：
    /// 后端没发 `name` 时 `displayName` 会退到 `code`（`HOURS_10` 这种英文枚举）或
    /// 「下一枚勋章」，两者上屏都是噪音。判据与首页那张卡的 `showsBadgeRow` 一致
    /// （`VolunteerHomeIncentive.swift:88`），不新造一套。
    ///
    /// 七枚全解锁时 `next` 为 null，四格全给已解锁的。
    static func cells(
        unlocked: [VolunteerBadgeDto],
        next: VolunteerNextBadgeDto?
    ) -> [Cell] {
        let showsNext = next?.hasDisplayableName == true
        let unlockedLimit = showsNext ? cellCount - 1 : cellCount
        var cells = unlocked.prefix(unlockedLimit).map(Cell.unlocked)
        if showsNext, let next {
            cells.append(.next(next))
        }
        return cells
    }

    /// 「下一枚」格子下面的两行小字：`夜跑守护` / `3/5`。
    ///
    /// 🔴 **不写「还差 N 就解锁」** —— `HIGH_RATED` 是「均分 ≥ 4.8 **且** ≥ 10 条评价」的
    /// 双条件，进度条满格也可能没解锁，那句话会变成我们兑现不了的承诺
    /// （理由逐字在 `VolunteerNextBadgeDto` 顶部）。
    ///
    /// 未知 `code` 拿不到量词时只给名字，不拼一个猜的分母。
    ///
    /// 卡在评分时**换掉**分数（#366）：格子里只有这一行小字，没有进度条 ——
    /// 「10/10」念起来就是「满了」，而勋章没解锁。条数在读屏那句里照常保留
    /// （`VolunteerAchievementsCopy.nextBadgeAccessibilityLabel`）。
    static func nextBadgeCaption(_ next: VolunteerNextBadgeDto) -> Caption {
        guard let unit = next.progressUnit,
              let target = next.target, target > 0,
              let current = next.current, current >= 0 else {
            return caption(name: next.displayName)
        }
        if next.isBlockedByRating {
            return caption(name: next.displayName, progress: VolunteerNextBadgeDto.ratingShortNote)
        }
        return caption(name: next.displayName, progress: "\(unit.display(current))/\(unit.display(target))")
    }

    /// 徽章格下面的两行字：上行名字，下行次要信息。
    struct Caption: Equatable {
        let title: String
        let detail: String?
    }

    /// 后端名字形如「陪跑达人 · 10 次」。挤在一行时，窄格会把它断成「陪跑达人 ·」「10 次」，
    /// 带进度时更糟（「陪跑达人 · 50 / 次 16/50」，2026-10-03 试用反馈）。
    /// 所以按「·」拆开：上行「陪跑达人」，下行是进度（下一枚）或「10 次」（已解锁）。
    /// 有进度时丢掉「50 次」—— 分母 50 已经说了同一件事。
    static func caption(name: String, progress: String? = nil) -> Caption {
        let parts = name.split(separator: "·", maxSplits: 1)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let title = parts.first else { return Caption(title: name, detail: progress) }
        return Caption(title: title, detail: progress ?? parts.dropFirst().first)
    }

    /// 「全部 N 枚 ›」里的 N 是**已解锁的枚数**，不是勋章总数。
    ///
    /// 🚩 后端 `badges[]` **只含已解锁的**（契约：「未解锁的不出现在列表里」），
    /// 客户端**拿不到总数**。设计稿上写的「全部 7 枚」是拿后端枚举的个数填的 ——
    /// 那个 7 住在后端 `VolunteerBadge` 里，客户端镜像它必然漂移，
    /// 而且解锁 3 枚的人点进去只会看到 3 枚，标题却说 7 枚。
    static func allLinkTitle(unlockedCount: Int) -> String {
        let count = max(0, unlockedCount)
        guard count > 0 else { return VolunteerProfileCopy.badgesLinkTitleWhenEmpty }
        return "全部 \(count) 枚"
    }
}

// MARK: - 文案

/// 志愿者「我」首屏的文案。
///
/// 🔴 **禁用「证明」「证书」「已认证」**（民政部令第 67 号，守卫 `volunteer-hours-credential`）。
/// 这一屏把服务时长和国标星级摆在最显眼的位置，是这条红线最容易被踩到的地方。
///
/// 🔴 **不催促、不倒计时、不设会变的门槛、不折算金额**
/// （`docs/research/volunteer-home-incentive-layer-20260914.md` §3）。
/// 星级那条「还差 N 小时」是允许的，因为门槛是**国家标准定的外部固定值**、不随用户表现漂移
/// ——「本月 8/10 次」那种自己跟自己比的目标才是 Moving Target。
enum VolunteerProfileCopy {
    // 页头（v3：大标题 + 右上角头像，身份行已删）
    static let pageTitle = "首页"
    static let settingsTitle = "设置"
    /// 🔴 **这句必须把设置里真有的东西列全。** 它是「陪跑培训」的**常驻**入口
    /// （`VolunteerOrderFlowViews.swift` 的设置列表里）唯一的可发现性来源 ——
    /// 首屏那个显眼的培训卡只在 `TRAINING_INCOMPLETE` 时出现，学完就消失，
    /// 而选修课和复习要靠这一条进。2026-09-15 补上「培训」二字：在此之前它逐条列了
    /// 六样却独独漏了培训，读屏用户按 hint 根本不知道能从这儿进去。
    static let settingsHint = "昵称、证书、培训、积分、固定搭档、邀请码和账号"

    // 主指标（v3：陪伴时长卡）
    static let impactSectionTitle = "我的陪伴"
    /// 陪伴时长卡左上角的卡名。
    static let durationCardTitle = "陪伴时长"
    static let heroUnit = "次陪跑"

    /// 主指标是时长时，完成次数退到它下面这一行（三列统计里没有次数，不写就丢了）。
    static func heroRunsDetail(_ count: Int) -> String { "共 \(count) \(heroUnit)" }
    /// 样例写「共陪跑 N 次」：卡名已经是「陪伴时长」，次数这一行换成动词在前的说法。
    static func durationCardRunsLine(_ count: Int) -> String { "共陪跑 \(count) 次" }

    /// 新人那句话。陈述现状 + 说清下一步在哪，**不催**。
    static let newcomerHeadline = "还没有完成的陪跑"
    static let newcomerDetail = "开启下面的\(VolunteerAvailabilityCopy.toggleTitle)后，系统会给你派第一单。"

    static func heroSpoken(_ headline: VolunteerProfileHeadline) -> String {
        switch headline {
        case .newcomer:
            return "\(impactSectionTitle)。\(newcomerHeadline)。\(newcomerDetail)"
        case .completed(let count, let minutes?):
            return "\(impactSectionTitle)。累计陪伴 \(RunRecordHistoryViewModel.serviceDuration(minutes))，\(heroRunsDetail(count))。"
        case .completed(let count, nil):
            return "\(impactSectionTitle)。已完成 \(count) \(heroUnit)。"
        }
    }

    // 星级卡
    //
    // 首屏、成就页、陪跑完成页三处共用这一套（2026-10-06 负责人定统一；此前只有首屏用）。
    // 还没到一星时，标题直接说还差多少（2026-10-03 试用反馈：「尚未达到」是否定说法），
    // 进度行就不再重复「还差」。
    static func starCardTitle(_ level: VolunteerStarLevelDto) -> String {
        let current = max(0, level.current ?? 0)
        guard current == 0, let target = level.nextTarget, target > 0 else {
            return VolunteerAchievementsCopy.starTitle(current: current)
        }
        let remaining = max(0, target - max(0, level.currentHours ?? 0))
        return "距离一星还差 \(remaining) 小时"
    }

    static func starCardProgress(_ level: VolunteerStarLevelDto) -> String {
        guard max(0, level.current ?? 0) == 0, let target = level.nextTarget, target > 0 else {
            return VolunteerAchievementsCopy.starProgressText(level)
        }
        return "已累计 \(max(0, level.currentHours ?? 0)) / \(target) 小时"
    }

    /// 整张卡的读屏标签会盖住子元素，所以要跟屏幕上的标题同口径，不能还念「尚未达到一星」。
    /// 「3 / 100」念出来是「斜杠」，读屏只说累计小时数。
    static func starCardAccessibilityLabel(_ level: VolunteerStarLevelDto) -> String {
        guard max(0, level.current ?? 0) == 0, let target = level.nextTarget, target > 0 else {
            return VolunteerAchievementsCopy.starAccessibilityLabel(level)
        }
        let section = VolunteerAchievementsCopy.starSectionTitle
        return "\(section)，\(starCardTitle(level))，已累计 \(max(0, level.currentHours ?? 0)) 小时。"
    }

    // 置顶 · 编辑（负责人 2026-11-04 看截图后要求，#694）
    static let pinnedSectionTitle = "置顶"
    static let pinnedEditTitle = "编辑"
    static let pinnedEditHint = "选择哪些卡片放在首页，并调整顺序"
    static let pinnedEditNavigationTitle = "编辑置顶"
    static let pinnedEditOthersTitle = "其他卡片"
    static let pinnedEditFooter = "按住右侧把手拖动可以调整顺序。使用读屏时，在卡片上用「上移」「下移」。"
    static let pinnedEditEmpty = "还没有置顶的卡片，从下面加一张。"
    static let pinnedHomeEmpty = "点「编辑」选择要放在首页的卡片。"
    static let pinnedHomeWaitingForFirstRun = "完成第一次陪跑后，连续陪跑和评分会显示在这里。"
    static let pinnedMoveUp = "上移"
    static let pinnedMoveDown = "下移"
    static func pinnedRemoveLabel(_ title: String) -> String { "把\(title)移出置顶" }
    static func pinnedAddLabel(_ title: String) -> String { "把\(title)加入置顶" }

    // 半宽卡
    static let streakCardTitle = "连续陪跑"
    static let streakWeeksUnit = "周"
    static func streakBestCaption(_ bestWeeks: Int) -> String { "最好 \(bestWeeks) 周" }
    static let partnersCardCaption = "跑者设你为固定搭档"
    static let partnersCardEmptyCaption = "还没有"
    static let ratingCardEmptyCaption = "还没有评价"
    static let partnersCardHint = "打开固定搭档，查看每位搭档和你们连续一起跑的周数"
    static let ratingCardHint = "打开评分，查看平均分和最近的评价"
    static let partnersSpokenWhenEmpty = "还没有跑者把你设为固定搭档"
    static let hoursUnit = "小时"
    static let minutesUnit = "分钟"

    /// 主数字按组拆开：每组「大数字 + 小量词」，与 `RunRecordHistoryViewModel.serviceDuration` 同一口径
    /// （`125` → `[("2","小时"),("5","分钟")]`，`4` → `[("4","分钟")]`，`120` → `[("2","小时")]`）。
    static func heroDurationParts(_ minutes: Int64) -> [(value: String, unit: String)] {
        let safe = max(0, minutes)
        let hours = safe / 60
        let rest = safe % 60
        var parts: [(value: String, unit: String)] = []
        if hours > 0 { parts.append(("\(hours)", hoursUnit)) }
        if rest > 0 || hours == 0 { parts.append(("\(rest)", minutesUnit)) }
        return parts
    }
    static let partnersCaption = "固定搭档"
    static let partnersUnit = "位"
    static let ratingCaption = "评分"
    static let ratingCountUnit = "条"
    static let ratingPlaceholder = "--"
    static let ratingSpokenWhenEmpty = "还没有收到评价"

    // 徽章
    static let badgesSectionTitle = "徽章"
    static let badgesLinkTitleWhenEmpty = "查看全部"
    static let badgesLinkHint = "打开服务成就，查看国标星级、全部勋章和累计服务时长"
    static let badgesEmpty = "完成第一次陪跑就会解锁第一枚徽章。"

    // 最近陪跑
    static let recentSectionTitle = "最近陪跑"
    static let recentLinkTitle = "全部记录"
    static let recentLinkHint = "打开陪跑记录，按月查看已完成的陪跑和未完成的预约"
    static let recentEmpty = "完成陪跑后会显示在这里。"
    /// 最近陪跑卡左上角的卡名（样例「跑后记录」）：点进去就是那一次的跑后记录。
    static let recentCardTitle = "跑后记录"
    static let recentCardHint = "打开这一次的跑后记录"
    /// 跑过但最近两个月没有记录。不说「没有陪跑」——更早的在「全部记录」里。
    static let recentNoneLately = "这两个月还没有陪跑记录，更早的在「全部记录」里。"
    static let recentLoadFailure = "最近陪跑暂时没加载出来。"
    static let recentRetry = "重新加载最近陪跑"

    // 作业区
    static let todoSectionTitle = "需要你处理"
}
