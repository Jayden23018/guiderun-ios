import SwiftUI

// 跑步中 / 跑完了页（`BlindRunCardsPage`，#968）用到的块：数字块、计划进度、已完成页的陪跑员行。
// 2026-12-01 起是整屏版，色与字号在 `Shared/RunScreenStyle.swift`。

// MARK: - 卡片底

/// 白卡：圆角 20，内边距由调用方给。
/// 在跑步中 / 跑完了页（`RunCardsScaffold`，`runScreenFlat`）里不画卡：只留上沿一条分隔线，左右内边距收到 8，
/// 与标题、数字块左对齐。别的页面（跑步详情的评价卡）照旧是白卡。
struct BlindRunCardSurface<Content: View>: View {
    var insets = EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
    @ViewBuilder let content: Content
    @Environment(\.runScreenFlat) private var isFlat

    var body: some View {
        if isFlat {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(EdgeInsets(top: insets.top, leading: 8, bottom: insets.bottom, trailing: 8))
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(RunScreenPalette.hairline)
                    .frame(height: 1)
                    .padding(.horizontal, 8)
                    .accessibilityHidden(true)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(insets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.Flow.surface)
            .clipShape(RoundedRectangle(cornerRadius: BlindRunCardsMetrics.cardCornerRadius, style: .continuous))
        }
    }
}

// MARK: - 数字块（两屏同一个位置）

/// 里程最大、左对齐，「公里」贴在数字右下。跑步中下面用时、每公里配速各占一行；跑完了两格并排、小一档。
/// 直接压在页底上，没有卡片底（2026-12-01，定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`）。
/// 三个数字照「跑步记录」上色：里程靛蓝、用时琥珀、配速青（同日装机后负责人选的「甲」）。
/// 还没有里程时不摆三个「--」：数字那一层照样占位（位置不跳），上面盖两行字说明这一刻。
/// 整块一个读屏元素，念「里程 … 用时 … 配速 …」。
///
/// 两端共用（陪跑员端跑步中 / 跑完了，#972）。identifier 由调用方按端写字面量（理由见 `RunCardsScaffold`）。
struct BlindRunHeroCard: View {
    let stats: TrackStats?
    let isFinished: Bool
    /// 非 `nil` = 整块念这一句，不用下面的默认念法（陪跑员端沿用 `VolunteerRunningHero.accessibilityLabel`）。
    var spokenLabel: String?
    /// 陪跑员暂停时数字全部退成标签色：计时停了，数字不在走。
    var isDimmed = false
    /// 地图页抽屉收起时的小号一行：里程 52pt，用时、配速 26pt 并排（定稿 `docs/ui/mockups/run-map-drawer-20261210/`）。
    /// 念法与大号相同。最大字号下没有地图、抽屉恒为拉起，不会走到这里。
    var isCompact = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var hasDistance: Bool { stats?.distanceKilometersText != nil }
    private func ink(_ color: Color) -> Color { isDimmed ? RunScreenPalette.label : color }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if isCompact { compactNumbers } else { numbers }
            }
            .opacity(hasDistance ? 1 : 0)
            if !hasDistance {
                waiting
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, isCompact ? 0 : 8)
        // 竖直方向永远按自己的高度排：页面竖直居中时内容一多，`minimumScaleFactor` 会把数字竖着压小（装机截图里跑者端就是这样）。
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel ?? spoken)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(stats?.distanceKilometersText ?? "0.00")
                    .flowFont(RunScreenMetrics.distanceFont, monospacedDigit: true)
                    .tracking(FlowMetrics.runDistanceTracking)
                    .foregroundColor(ink(RunScreenPalette.distance))
                    // 裁掉这个数字等于裁掉这一屏，宁可缩也不换行。
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(BlindRunCardsCopy.distanceUnit)
                    .flowFont(RunScreenMetrics.distanceUnitFont)
                    .foregroundColor(RunScreenPalette.label)
                    .fixedSize()
            }
            // 系统字体这一档字号自带的上下留白约多 20pt，标准字号档收回来。
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 0 : -BlindRunCardsMetrics.distanceLineTrim)

            // 跑步中一行一个（三个数撑满中间那块，负责人嫌居中后上下空白太大）；跑完了并排、小一档，下面还有别的行。
            // 最大字号一律上下排。不用 `ViewThatFits`，理由见 `RunExperienceRatingPicker`。
            let layout = isFinished && !dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 44))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            layout {
                metric(stats?.durationClockText, label: BlindRunCardsCopy.durationLabel, color: RunScreenPalette.duration)
                metric(stats?.paceClockText, label: BlindRunCardsCopy.paceLabel, color: RunScreenPalette.pace)
            }
            .padding(.top, 8)
        }
    }

    /// 收起档：一行三个数，标签在用时、配速上面。
    private var compactNumbers: some View {
        HStack(alignment: .lastTextBaseline, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(stats?.distanceKilometersText ?? "0.00")
                    .flowFont(RunScreenMetrics.compactDistanceFont, monospacedDigit: true)
                    .tracking(FlowMetrics.runDistanceTracking)
                    .foregroundColor(ink(RunScreenPalette.distance))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(BlindRunCardsCopy.distanceUnit)
                    .flowFont(RunScreenMetrics.compactUnitFont)
                    .foregroundColor(RunScreenPalette.label)
                    .fixedSize()
            }
            compactMetric(stats?.durationClockText, label: BlindRunCardsCopy.durationLabel, color: RunScreenPalette.duration)
            compactMetric(stats?.paceClockText, label: BlindRunCardsCopy.paceLabel, color: RunScreenPalette.pace)
        }
    }

    private func compactMetric(_ value: String?, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .flowFont(RunScreenMetrics.compactLabelFont)
                .foregroundColor(RunScreenPalette.label)
                .lineLimit(1)
            Text(value ?? "--")
                .flowFont(RunScreenMetrics.compactMetricFont, monospacedDigit: true)
                .foregroundColor(ink(color))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
    }

    /// 还没有里程的那一刻。不写数字（没有就是没有），不写「刚开跑」（中途重进这一页时也会走到这里）。
    private var waiting: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(BlindRunCardsCopy.waitingTitle(isFinished: isFinished))
                .flowFont(BlindRunCardsMetrics.waitingTitleFont)
                .foregroundColor(RunScreenPalette.primaryText)
            Text(BlindRunCardsCopy.waitingBody(isFinished: isFinished))
                .flowFont(BlindRunCardsMetrics.waitingBodyFont)
                .foregroundColor(RunScreenPalette.label)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func metric(_ value: String?, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value ?? "--")
                .flowFont(isFinished ? RunScreenMetrics.finishedMetricFont : RunScreenMetrics.runningMetricFont, monospacedDigit: true)
                .tracking(FlowMetrics.runDistanceTracking)
                .foregroundColor(ink(color))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .flowFont(RunScreenMetrics.labelFont)
                .foregroundColor(RunScreenPalette.label)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 拿不到数据时说清是在获取，不念「杠杠」。
    private var spoken: String {
        guard let stats, let distance = stats.distanceText else { return "里程、用时和配速正在获取" }
        return ["\(BlindRunCopy.distanceSpokenLabel) \(distance)",
                stats.durationText.map { "\(BlindRunCardsCopy.durationLabel) \($0)" },
                stats.averagePaceText.map { "\(BlindRunCopy.metricPaceLabel(isFinished: isFinished)) \($0)" }]
            .compactMap { $0 }.joined(separator: "，")
    }
}

// MARK: - ⑦ 计划进度

/// 一条细进度条 + 下面一行「计划跑 5 公里 · 47%」，直接压在页底上（2026-12-01 起不再是白卡）。
/// 只用订单上的计划里程和已记录的里程，两个都是真数：没填计划里程整块不出现；还没有里程时横条是空的。
/// 两端共用，identifier 由调用方挂。
struct BlindRunPlanCard: View {
    let plannedMeters: Int?
    let stats: TrackStats?
    @Environment(\.runScreenFinished) private var isFinished

    var body: some View {
        if let plannedMeters, plannedMeters > 0, let plan = RunPlanFormat.plannedDistance(meters: plannedMeters) {
            let ratio = (stats?.distanceMeters).map { max($0, 0) / Double(plannedMeters) }
            let progress = ratio.map { $0 >= 1 ? BlindRunCardsCopy.planReached : "\(Int(($0 * 100).rounded(.down)))%" }
            VStack(alignment: .leading, spacing: 8) {
                Capsule()
                    .fill(RunScreenPalette.track)
                    .frame(height: RunScreenMetrics.planBarHeight)
                    .overlay(alignment: .leading) {
                        GeometryReader { geometry in
                            Capsule()
                                .fill(RunScreenPalette.accent(isFinished: isFinished))
                                .frame(width: geometry.size.width * min(ratio ?? 0, 1))
                        }
                    }
                Text([BlindRunCardsCopy.planTitle(plan), progress].compactMap { $0 }.joined(separator: " · "))
                    .flowFont(RunScreenMetrics.labelFont, monospacedDigit: true)
                    .foregroundColor(RunScreenPalette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(BlindRunCardsCopy.planSpoken(plan: plan, progress: progress))
        }
    }
}

// MARK: - ⑧ 陪跑员卡

/// 定稿图：头像、名字、第二行（同跑次数，没有就写搭档状态），右边一个灰底胶囊「设为固定搭档」。
/// 一行，卡高 72：上下内边距只留 4，名字那一行和胶囊各自的可点区 64 正好填满卡片，左右相邻不重叠。
/// 点名字进这个人的页面（举报、不再匹配都在那里），动作与跑步详情那一节相同。
struct BlindRunPartnerCard: View {
    @ObservedObject var feedback: RunnerRunFeedbackViewModel
    let orderId: Int64
    var togetherLine: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let tintIndex = 2
    private var displayName: String { feedback.volunteerName ?? PartnerStreakCopy.unknownVolunteerName }
    private var spokenName: String {
        feedback.volunteerName?.unmaskedForSpeech.nilIfBlank ?? PartnerStreakCopy.unknownVolunteerName
    }
    private var secondLine: String? { togetherLine ?? feedback.partnerStatus.text }
    private var showsAddButton: Bool { feedback.partnerStatus == .notPartner && !feedback.didBlockVolunteer }

    var body: some View {
        if let row = feedback.personRow {
            BlindRunCardSurface(insets: EdgeInsets(top: 4, leading: 18, bottom: 4, trailing: 18)) {
                // 最大字号下按钮排到名字下面，不并排。
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    personLink(row)
                    if showsAddButton { addChip }
                }
                if let notice = feedback.favoriteNotice {
                    outcome(notice, color: AppColors.success)
                }
                if let failure = feedback.favoriteErrorMessage {
                    outcome(failure, color: AppColors.destructive)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("blindRunCardsPartner")
        }
    }

    private func personLink(_ row: PartnerRow) -> some View {
        NavigationLink {
            BlindPartnerDetailView(
                row: row,
                index: Self.tintIndex,
                setFavorite: { isFavorite in await feedback.setFavorite(isFavorite) },
                onBlocked: { await feedback.volunteerBlocked() },
                reportOrderId: orderId,
                showsFavoriteActions: feedback.partnerStatus != .unknown
            )
        } label: {
            HStack(spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize {
                    BlindPartnerAvatar(name: displayName, tint: BlindPartnerAvatar.tint(for: row, index: Self.tintIndex))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName)
                        .flowFont((18, .bold, .headline))
                        .foregroundColor(AppColors.Flow.primaryText)
                    if let secondLine {
                        Text(secondLine)
                            .flowFont(FlowV2Fonts.subhead())
                            .foregroundColor(AppColors.Flow.secondaryText)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([spokenName, secondLine].compactMap { $0 }.joined(separator: "，"))
        .accessibilityHint("点击查看这位陪跑员，可以举报或不再匹配")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("blindRunCardsPartnerRow")
    }

    /// 灰底胶囊，看得见的部分 44pt 高，可点区撑到 64pt（撑在 label 里，外挂 frame 撑不大可点区）。
    private var addChip: some View {
        Button {
            Task { await feedback.addVolunteerToFavorites() }
        } label: {
            Text(feedback.isUpdatingFavorite ? "正在设置…" : PartnerStreakCopy.blindAddTitle)
                .flowFont((16, .semibold, .callout))
                .foregroundColor(AppColors.Flow.primaryText)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(minHeight: 44) // guard:allow small-touch-target 只是看得见的胶囊，可点区是下一行的 64pt
                .background(Capsule().fill(AppColors.ButtonPalette.neutralFill))
                .frame(minHeight: AppTouchTarget.blindPrimary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(feedback.isUpdatingFavorite)
        .accessibilityLabel(PartnerStreakCopy.addFavoriteTitle(spokenName))
        // 🔴 承诺只能说到「更可能」：收藏只是派单加分。
        .accessibilityHint(PartnerStreakCopy.favoriteExplanation)
        .accessibilityIdentifier("blindRunCardsAddFavoriteButton")
    }

    private func outcome(_ text: String, color: Color) -> some View {
        Text(text)
            .font(AppFonts.body())
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 8)
    }
}
