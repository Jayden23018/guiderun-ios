import SwiftUI

// MARK: - 跑步中（v7 ⑦）

/// 跑步中头卡的全部内容。纯类型，用例 `VolunteerRunningHeroTests`。
///
/// 数据只有跑者那一份 `blindStats`（与跑者端同一个端点、同一份数字），目标来自订单的
/// `plannedDistanceMeters`。**不画「折返」**：画布的「2.50 折返」默认原路往返，
/// 而契约里没有路线形状，绕圈跑时那个标记是错的。
struct VolunteerRunningHero: Equatable {
    struct Goal: Equatable {
        /// 0…1，跑过目标钳在 1。
        let progress: Double
        let text: String
        let isReached: Bool
    }

    let eyebrow: String
    /// 两位小数的公里数；还没有数据时 `--`（刚起跑的十几秒轨迹点不够，那是空态不是错误）。
    let distance: String
    let duration: String
    let pace: String
    /// `nil` = 订单没有计划里程 ⇒ 不画进度条。
    let goal: Goal?
    /// 头卡下方那一条提示（同一时间最多一条）。屏幕版带掩码姓名，读屏版不带。
    let notice: String?
    let noticeSpoken: String?
    let accessibilityLabel: String
    /// 数字块念的那一句：同 `accessibilityLabel`，但不带目标进度 ——
    /// 计划进度卡（`BlindRunPlanCard`）自己会念，彩色卡再念一遍就是两遍（#972，同盲人端 #968）。
    let cardAccessibilityLabel: String

    static let title = "陪跑中"
    /// 跑过目标不足 50 米不说「多跑了」：公里数是一位小数（#846 D8），十几米会写成「多跑了 0.1」。
    static let overrunThresholdMeters: Double = 50

    static func make(
        order: OrderDetailResponse,
        stats: TrackStats?,
        isPeerLocationFresh: Bool,
        isPeerAlertAcknowledged: Bool
    ) -> Self {
        let place = order.startAddress?.nilIfBlank
        let name = order.blindName?.nilIfBlank ?? VolunteerOrderFlowCopy.unknownRunnerName
        let spokenName = order.blindNameForSpeech

        let goal = order.plannedDistanceMeters.flatMap { planned -> Goal? in
            guard planned > 0 else { return nil }
            let target = RunPlanFormat.kilometresValue(Double(planned) / 1_000)
            guard let run = stats?.distanceMeters else {
                return Goal(progress: 0, text: "目标 \(target) 公里", isReached: false)
            }
            let over = run - Double(planned)
            if over >= 0 {
                let extra = over >= overrunThresholdMeters ? " · 多跑了 \(RunPlanFormat.kilometresValue(over / 1_000))" : ""
                return Goal(progress: 1, text: "已完成 \(target) 公里目标\(extra)", isReached: true)
            }
            return Goal(
                progress: run / Double(planned),
                text: "还剩 \(RunPlanFormat.kilometresValue(-over / 1_000)) 公里 · 目标 \(target)",
                isReached: false
            )
        }

        // 已确认的求助排在前面：那是「他还在求助、只是有人接手了」，比位置断了更要紧。
        // 未确认的不走这里 —— 全屏告警和求助结果区已经在说。
        let notice: (String, String)?
        if isPeerAlertAcknowledged {
            let status = EmergencySafetyCopy.volunteerPeerStatusAcknowledged
            notice = ("\(name)的求助\(status)", "\(spokenName)的求助\(status)")
        } else if !isPeerLocationFresh {
            let stale = EmergencySafetyCopy.volunteerPeerLocationStale
            notice = ("\(stale)\(name)的位置", "\(stale)\(spokenName)的位置")
        } else {
            notice = nil
        }

        func spoken(_ label: String, _ value: String?) -> String {
            value.map { "\(label) \($0)" } ?? "\(label)，正在获取"
        }
        let spokenParts = [
            place.map { "\(title)，\($0)" } ?? title,
            spoken("已跑", stats?.distanceText),
            spoken("时长", stats?.durationText),
            spoken("配速", stats?.averagePaceText),
        ]

        return Self(
            eyebrow: place.map { "\(title) · \($0)" } ?? title,
            distance: stats?.distanceKilometersText ?? "--",
            duration: stats?.durationClockText ?? "--",
            pace: stats?.paceClockText ?? "--",
            goal: goal,
            notice: notice?.0,
            noticeSpoken: notice?.1,
            accessibilityLabel: (spokenParts + [goal?.text.replacingOccurrences(of: " · ", with: "，")]).compactMap { $0 }.joined(separator: "。"),
            cardAccessibilityLabel: spokenParts.compactMap { $0 }.joined(separator: "。")
        )
    }
}

/// 陪跑员跑步中那一屏（整屏版，2026-12-01；定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`，取代 v8 卡片页 #972）。
/// 与盲人端 ⑦（`BlindRunDrawerContent`）同一套内容：标题「陪跑中」→ 一条提示（走散 / 收不到位置 / 电量低 / 定位弱）
/// → 数字块（里程、用时、每公里配速）→ 计划进度 → 结果面；
/// 底部三个圆键：让跑者手机响、长按 2 秒结束（中间，#962 删了取消）、耳机语音播报。暂停中换成：让跑者手机响、继续（中间）、长按结束。
/// 右上角红色实心「求助」开跑步中求助面板（V5，面板本身不改）。
/// 2026-12-10 起外壳换成 `BlindOrderTrackingView`：地图常驻上半屏，下面是抽屉，收起是一行小数字、拉起是整屏大数字
/// （`docs/ui/mockups/run-map-drawer-20261210/`）；三个圆键作为 `bottom` 贴底不随抽屉动。
///
/// 求助走云端还是本地拨号只读 `VolunteerOrderSOSMode.resolve`（AGENTS §6）：这一页只在 `IN_PROGRESS` 出现，结果恒为云端。
/// 不画「折返」：契约里没有路线形状。
///
/// 自己 `@ObservedObject` 持有 coordinator：`AppState.emergencyCoordinator` 是 `let`，
/// 在宿主 body 里读它**读得到值但不跟着更新**（记忆 `nested-observableobject-does-not-republish`）。
struct VolunteerRunningPage<Footer: View>: View {
    @ObservedObject var coordinator: EmergencyCoordinator
    let order: OrderDetailResponse
    let stats: TrackStats?
    let isPeerLocationFresh: Bool
    /// 上半屏地图：跑者最新位置、本机位置、已跑路线（宿主给）。
    let mapInput: BlindTrackingMapInput
    let isFinishing: Bool
    let isFinishEnabled: Bool
    let onBack: () -> Void
    let onHelp: () -> Void
    /// 底部唯一的结束入口。跑步中**没有取消入口**（负责人 2026-11-12 定「整个删掉」，#962）：
    /// 要离开走右上角求助面板或长按结束。别把取消加回来，也别收进「···」。
    let onFinish: () -> Void
    /// 提示（走散 / 电量低 / 定位弱）、暂停与继续。
    let tip: VolunteerRunTip?
    let isTogglingPause: Bool
    let onResume: () -> Void
    /// 「让跑者手机响」那枚圆键。`isRinging` = 后端 `ringingUntil` 之前；登录过期时不可点（同求助面板那一行）。
    var isRinging = false
    var isRingEnabled = true
    var onRing: () -> Void = {}
    /// 已请跑者确认安全、在等（#902）。`nil` = 没在等，页面与改动前一样。
    var finishSafety: VolunteerFinishSafetyNotice?
    /// 求助结果、响铃结果、流转失败文案。**这一页唯一的可见失败面**。
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var hero: VolunteerRunningHero {
        .make(
            order: order,
            stats: stats,
            isPeerLocationFresh: isPeerLocationFresh,
            isPeerAlertAcknowledged: coordinator.volunteerAlert?.isAcknowledged == true
        )
    }

    private var isPaused: Bool { order.isRunPaused }

    private var notice: VolunteerRunningNotice? {
        .resolve(
            isPeerAlertAcknowledged: coordinator.volunteerAlert?.isAcknowledged == true,
            heroHasNotice: hero.notice != nil,
            tip: tip
        )
    }

    var body: some View {
        let hero = hero
        return BlindOrderTrackingView(
            status: order.status,
            mapInput: mapInput,
            topBar: VolunteerOrderTopBar(
                surface: .onMap,
                onBack: onBack,
                isCloudHelp: VolunteerOrderSOSMode.resolve(status: order.status) == .cloud,
                isHelpBusy: coordinator.state.isBusy,
                onHelp: onHelp
            ),
            bottom: OrderFlowBottomActions(
                owner: .volunteer, primary: nil, secondary: AnyView(bottomControls), safetyHub: nil
            ),
            handleLabel: BlindTrackingDrawerCopy.runningHandleLabel,
            handleHint: BlindTrackingDrawerCopy.runningHandleHint,
            drawer: { detent in drawerContent(hero: hero, detent: detent) },
            timeline: { EmptyView() },
            footer: { footer() }
        )
        .environment(\.runScreenFlat, true)
        .environment(\.runScreenFinished, false)
        .animation(.easeInOut(duration: 0.25), value: notice)
        .animation(.easeInOut(duration: 0.25), value: isPaused)
    }

    /// 抽屉内容。收起：提示条 → 标题 → 小号一行数字 → 计划进度；拉起：同样的顺序，数字换大号。
    /// 提示排在标题上面（定稿 V3）：出现时把标题往下推。
    /// 确认安全那条排在其余提示前面：这时陪跑员最想知道的是「对方确认了没有、我什么时候能结束」。
    @ViewBuilder
    private func drawerContent(hero: VolunteerRunningHero, detent: BlindTrackingDrawerDetent) -> some View {
        VStack(alignment: .leading, spacing: BlindRunCardsMetrics.runningGap) {
            if let finishSafety {
                FlowNoticeBar(text: finishSafety.text)
                    .accessibilityIdentifier("volunteerFinishSafetyNotice")
            }
            // 同一时刻只有一条（`VolunteerRunningNotice`）。
            switch notice {
            case .hero:
                if let text = hero.notice {
                    FlowNoticeBar(text: text)
                        .accessibilityLabel(hero.noticeSpoken ?? text)
                        .accessibilityIdentifier("volunteerRunningNotice")
                }
            case .tip(let tip):
                VolunteerRunTipBar(tip: tip, name: order.runnerShortName)
            case .none:
                EmptyView()
            }
            header
            // 整块一个读屏元素，沿用 v7 统计块的 identifier 与念法（UI 用例拿它判「进了跑步中页」）。
            BlindRunHeroCard(
                stats: stats, isFinished: false, spokenLabel: heroSpoken(hero), isDimmed: isPaused,
                isCompact: detent == .collapsed
            )
            .accessibilityIdentifier("volunteerRunningStatsCard")
            BlindRunPlanCard(plannedMeters: order.plannedDistanceMeters, stats: stats)
                .accessibilityIdentifier("volunteerRunPlanCard")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 标题

    /// 标题「陪跑中」，收不到跑者位置时下面一行「● 定位信号弱」；读屏仍念「和李明一起跑步中。定位正常」。
    /// 暂停时换成「已暂停 · 18:32」/「暂停期间不计志愿时长」。
    private var header: some View {
        let companion = BlindRunCardsCopy.companion(name: order.blindName?.nilIfBlank ?? order.runnerShortName)
        let spokenCompanion = "和\(order.runnerShortName.unmaskedForSpeech)一起跑步中"
        let freshness = isPeerLocationFresh ? BlindRunCopy.locationFresh : BlindRunCopy.locationStale
        return RunCardsHeader(
            title: isPaused ? VolunteerRunCopy.pausedTitle(elapsed: order.run?.elapsedClockText) : VolunteerRunningHero.title,
            companion: companion,
            isLocationFresh: isPeerLocationFresh,
            note: isPaused ? VolunteerRunCopy.pausedBody : nil
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isPaused
                ? "\(VolunteerRunCopy.pausedTitle(elapsed: order.run?.elapsedClockText))，\(VolunteerRunCopy.pausedBody)。\(spokenCompanion)"
                : "\(spokenCompanion)。\(freshness)"
        )
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("volunteerRunningHeader")
    }

    /// 数字块的念法沿用 v7 统计块：「陪跑中，地点。已跑 … 时长 … 配速 …」，暂停时前面先说暂停。
    /// 不带目标进度：下面的计划进度卡自己念（#972 审查）。
    private func heroSpoken(_ hero: VolunteerRunningHero) -> String {
        isPaused
            ? "\(VolunteerRunCopy.pausedTitle(elapsed: order.run?.elapsedClockText))，\(VolunteerRunCopy.pausedBody)。\(hero.cardAccessibilityLabel)"
            : hero.cardAccessibilityLabel
    }

    // MARK: 底部

    /// 一排三个圆键，中间那个大。平时：响铃 · 长按结束 · 播报；暂停中：响铃 · 继续 · 长按结束（一屏只有一个大键）。
    /// 读屏顺序就是从左到右。暂停中不放播报开关：计时停着，没有东西可播。
    private var bottomControls: some View {
        // AX 档说明文字折成几行、行数不一，按顶边对齐让三个圆键在同一高度（#790）；常规字号仍按底边对齐。
        HStack(alignment: dynamicTypeSize.isAccessibilitySize ? .top : .bottom, spacing: 8) {
            VolunteerRunRingCard(
                runnerNameSpoken: order.runnerShortName.unmaskedForSpeech,
                isRinging: isRinging,
                isRingEnabled: isRingEnabled,
                isEnabled: VolunteerRunRingCard.isTappable(isRingEnabled: isRingEnabled, isRinging: isRinging),
                onRing: onRing
            )
            if isPaused {
                resumeKey
                VolunteerFinishLongPressButton(
                    isPerformingAction: isFinishing,
                    isEnabled: isFinishEnabled,
                    style: .ringCompact,
                    onFinish: onFinish
                )
            } else {
                VolunteerFinishLongPressButton(
                    isPerformingAction: isFinishing,
                    isEnabled: isFinishEnabled,
                    style: .ring,
                    onFinish: onFinish
                )
                VolunteerRunVoiceToggle()
            }
        }
        .padding(.bottom, 4)
        .animation(.easeInOut(duration: 0.25), value: isPaused)
    }

    /// 暂停中间那枚大键「继续陪跑」。
    private var resumeKey: some View {
        Button(action: onResume) {
            VStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: RunScreenMetrics.mainKeyDiameter, height: RunScreenMetrics.mainKeyDiameter)
                    .background(Circle().fill(RunScreenPalette.mainKey))
                    .accessibilityHidden(true)
                RunKeyCaption(text: VolunteerRunCopy.resume)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isTogglingPause)
        .opacity(isTogglingPause ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(VolunteerRunCopy.resume)
        .accessibilityHint("恢复计时")
        .accessibilityIdentifier("volunteerRunResumeButton")
        .transition(.opacity)
    }
}
