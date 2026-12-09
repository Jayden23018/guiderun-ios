import SwiftUI

// MARK: - 陪跑员订单页 ⑧ 跑完了（地图 + 抽屉，2026-12-10）
//
// 定稿 `docs/ui/mockups/run-map-drawer-20261210/`：外壳与出发、汇合、跑步中同一个 `BlindOrderTrackingView`，
// 地图画整条路线；抽屉收起是标题「跑完了」→ 数字块 → 志愿时长 → 志愿服务星级，
// 拉起后多出跑者行（右边「上报问题」）与「查看跑步记录」。底部「完成」藏青胶囊。不放竖线、不套白卡。
extension VolunteerOrderFlowPage {
    func finishedCardsLayout(order: OrderDetailResponse) -> some View {
        var input = mapInput ?? BlindTrackingMapInput(meetPoint: order.startCoordinate)
        input.peerTitle = "跑者"
        // 整条轨迹用跑完了页算数字的同一份 `/track`；没拉到就是空，地图退回集合点。
        input.route = finishedTrack?.primaryRouteCoordinates ?? []
        return BlindOrderTrackingView(
            status: order.status,
            mapInput: input,
            topBar: topBar(surface: .onMap),
            bottom: OrderFlowBottomActions(owner: .volunteer, primary: trackingPrimary, safetyHub: nil, usesNavyPrimary: true, isPlain: true),
            handleLabel: "跑步结果",
            handleHint: "双击切换展开和收起，展开后能看跑步记录和上报问题",
            drawer: { detent in finishedDrawer(order: order, detent: detent) },
            timeline: { EmptyView() },
            footer: { footer() }
        )
        .environment(\.runScreenFlat, true)
        .environment(\.runScreenFinished, true)
    }

    private func finishedDrawer(order: OrderDetailResponse, detent: BlindTrackingDrawerDetent) -> some View {
        let stats = VolunteerRunFinishedSummary.stats(order: order, track: finishedTrack)
        return VStack(alignment: .leading, spacing: BlindRunCardsMetrics.finishedGap) {
            finishedHeader(order: order)
            BlindRunHeroCard(stats: stats, isFinished: true)
                .accessibilityIdentifier("volunteerRunFinishedHero")
            if let minutes = VolunteerRunFinishedSummary.serviceMinutes(stats: stats) {
                VolunteerFinishedServiceRow(minutes: minutes)
            }
            VolunteerCompletionStarProgress()
            if detent == .expanded {
                VolunteerFinishedRunnerCard(
                    order: order,
                    report: rows.first { $0.action == .reportIssue },
                    onReport: { onRowAction(.reportIssue) }
                )
                if let record = rows.first(where: { $0.action == .viewRunRecord }) {
                    runRecordLink(record)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 「跑完了」+「和李*一起 · 今天 7:02–7:44」。念法与焦点沿用 v7 抽屉标题（同一个 identifier，状态一变读屏焦点落这里）。
    private func finishedHeader(order: OrderDetailResponse) -> some View {
        RunCardsHeader(
            title: VolunteerOrderFlowCopy.completedDrawerTitle,
            companion: VolunteerRunFinishedSummary.subtitle(order: order, track: finishedTrack)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hero.accessibilityLabel)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("volunteerOrderFlowStatusCard")
        .accessibilityFocused($headerFocused)
    }

    /// 卡片下面居中一行「查看跑步记录 ›」（批准稿），可点区撑到 64pt。
    private func runRecordLink(_ row: VolunteerOrderFlowPresentation.Row) -> some View {
        Button { onRowAction(.viewRunRecord) } label: {
            HStack(spacing: 4) {
                Text(row.value)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .flowFont(FlowV2Fonts.callout())
            .foregroundColor(AppColors.Flow.secondaryText)
            .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityHintIfPresent(row.accessibilityHint)
        .accessibilityIdentifier("volunteerOrderFlowRow-runRecord")
    }
}

// MARK: - 跑完了页的数字与副标题（纯逻辑，用例 `VolunteerRunFinishedSummaryTests`）

enum VolunteerRunFinishedSummary {
    /// 「志愿时长」那一行的分钟数：同数字块的用时（暂停期间计时停着，不含在内）。没有用时或不足 1 分钟就没有这一行。
    static func serviceMinutes(stats: TrackStats?) -> Int64? {
        guard let seconds = stats?.durationSeconds else { return nil }
        let minutes = (seconds + 30) / 60
        return minutes > 0 ? minutes : nil
    }

    /// 彩色卡的数字：先用 `/track` 的跑者那一份（与盲人端、跑步中同一份数）；还没拉到或拉失败时退回订单上的实跑里程与用时。
    /// 退回时不算配速（没有就是没有，卡上那一格写「--」）。两样都没有时彩色卡写「稍等一下」，不摆三个杠。
    static func stats(order: OrderDetailResponse, track: OrderTrackResponse?) -> TrackStats? {
        if let stats = track?.blindStats, stats.distanceMeters != nil { return stats }
        guard let meters = order.actualDistanceMeters, meters > 0 else { return track?.blindStats }
        return TrackStats(
            distanceMeters: Double(meters),
            durationSeconds: order.actualDurationSeconds.map(Int64.init),
            avgPaceSecPerKm: nil
        )
    }

    /// 副标题：「和李*一起 · 今天 7:02–7:44」（批准稿）。起止时间取跑者轨迹第一个点和最后一个点的记录时刻 ——
    /// 订单详情里没有开跑 / 结束时刻，轨迹是唯一的真数。轨迹没拉到、不足两个点或时刻解析不了时，
    /// 退回「和李*一起 · 第 N 次」（一起跑过两次以上才写次数），再不行只写「和李*一起」。
    static func subtitle(
        order: OrderDetailResponse,
        track: OrderTrackResponse?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let companion = BlindRunCardsCopy.companion(name: order.blindName?.nilIfBlank ?? order.runnerShortName)
        if let range = timeRange(track: track, now: now, calendar: calendar) {
            return "\(companion) · \(range)"
        }
        let count = order.completedTogetherCount ?? 0
        return count > 1 ? "\(companion) · 第 \(count) 次" : companion
    }

    /// 「今天 7:02–7:44」。开跑那一刻的日子沿用 `RunPlanFormat.shortStart`（今天 / 明天 / 月日）。
    static func timeRange(track: OrderTrackResponse?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let points = track?.blindTrack, points.count >= 2,
              let first = points.first?.recordedAt, let last = points.last?.recordedAt,
              let end = last.backendTimestamp,
              let start = RunPlanFormat.shortStart(first, now: now, calendar: calendar) else { return nil }
        return "\(start)–\(DateFormatter.aidRunDisplayClock.string(from: end))"
    }
}

// MARK: - 跑者卡

/// 头像、名字（掩码）、「全盲 · 陪跑绳」，右边灰底胶囊「上报问题」。样子同盲人 v8 的陪跑员卡（`BlindRunPartnerCard`）：
/// 一行、卡高 72，名字那一行与胶囊各自的可点区 64；最大字号下胶囊排到名字下面、不放头像。
/// 名字不可点：陪跑员端没有跑者详情页，举报 / 不再匹配在顶栏「···」。
struct VolunteerFinishedRunnerCard: View {
    let order: OrderDetailResponse
    /// `nil` = 这一屏没有「上报问题」（展示层没给这一行）。
    let report: VolunteerOrderFlowPresentation.Row?
    let onReport: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var name: String { order.blindName?.nilIfBlank ?? VolunteerOrderFlowCopy.unknownRunnerName }
    private var needs: String? { order.escortNeeds.map(\.value).joined(separator: " · ").nilIfBlank }

    var body: some View {
        BlindRunCardSurface(insets: EdgeInsets(top: 4, leading: 18, bottom: 4, trailing: 18)) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                person
                if let report { reportChip(report) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("volunteerRunFinishedRunnerCard")
    }

    private var person: some View {
        HStack(spacing: 12) {
            if !dynamicTypeSize.isAccessibilitySize {
                BlindPartnerAvatar(name: name, tint: AppColors.primary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .flowFont((18, .bold, .headline))
                    .foregroundColor(AppColors.Flow.primaryText)
                if let needs {
                    Text(needs)
                        .flowFont(FlowV2Fonts.subhead())
                        .foregroundColor(AppColors.Flow.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .leading)
        .accessibilityElement(children: .ignore)
        // 读屏不念掩码星号（`blindNameForSpeech`），同 v7 跑者行。
        .accessibilityLabel(
            ["\(VolunteerOrderFlowCopy.runnerLabel)\(order.blindNameForSpeech)", needs?.replacingOccurrences(of: " · ", with: "，")]
                .compactMap { $0 }.joined(separator: "，")
        )
    }

    /// 灰底胶囊，看得见的部分 44pt 高，可点区撑到 64pt（撑在 label 里，外挂 frame 撑不大可点区）。
    private func reportChip(_ row: VolunteerOrderFlowPresentation.Row) -> some View {
        Button(action: onReport) {
            Text(row.value)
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
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityHintIfPresent(row.accessibilityHint)
        .accessibilityIdentifier("volunteerOrderFlowRow-reportIssue")
    }
}
