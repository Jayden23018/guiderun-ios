import SwiftUI

// MARK: - 跑步中加进旧页的新能力（DECISIONS-v2 V4–V8、V11；交付包 08 §二–§五）
//
// 挂在 #227 的 v2 跑步页 `VolunteerRunningPage` 上（V4 原定「旧页不动」，负责人 09-26 改为整页换 v2，
// 本变更随之移植）。这里只放**加进去**的东西：提示条、耳机语音播报开关、跑步中求助面板。
// 节奏卡 / 信号卡 2026-10-07 随跑者端节奏按钮一起删除（OpenSpec `redesign-blind-runner-screens-a`）。
// 判定都是纯函数，用例在 `RunningRhythmAndHelpTests`。

enum VolunteerRunCopy {
    static let voiceToggleTitle = "耳机语音播报"
    static let voiceToggleSubtitle = "每 1 公里播报一次里程和用时"
    static func kilometerAnnouncement(km: Int, duration: String) -> String { "\(km) 公里，用时 \(duration)" }

    static func separatedTitle(_ name: String) -> String { "你和\(name)好像走散了" }
    static let separatedBody = "先确认对方在身边。"
    static func batteryLowTitle(_ name: String) -> String { "\(name)的手机电量低" }
    static let batteryLowBody = "跑完记得提醒对方充电。"
    static let weakLocationTitle = "定位信号弱"
    static let weakLocationBody = "距离暂时可能不准，信号恢复后会校正。"

    static func pausedTitle(elapsed: String?) -> String {
        elapsed.map { "已暂停 · 计时停在 \($0)" } ?? "已暂停"
    }
    /// 🔴 不写「客服已收到通知」：暂停通知客服是后端的事，客户端拿不到送达结果（design.md D6）。
    static let pausedBody = "暂停期间不计志愿时长"
    static let resume = "继续陪跑"
    static let pausedSpoken = "已暂停计时"
    static let resumedSpoken = "继续陪跑，计时已恢复"

    // 求助面板
    static let helpTitle = "需要帮助？"
    static let helpSubtitle = "计时不受影响"
    static func pauseRowTitle(_ name: String) -> String { "\(name)需要停下来" }
    /// 不写「并告知客服」：暂停后通知客服是后端的事（V8），客户端核实不了（同 `pausedBody`）。
    static let pauseRowSubtitle = "暂停计时，暂停期间不计志愿时长"
    /// 走散时让跑者手机响（后端 #445 起跑步中可按，推翻 DECISIONS-v2 V5 / V12 的「跑步中响铃不做」）。
    static func ringRowTitle(_ name: String) -> String { "让\(name)的手机响起来" }
    /// 只说这一按是做什么的，不说「对方会听到」：送没送到看接口的 `delivered`，没送到另有提示。
    static let ringRowSubtitle = "走散时用 · 请对方原地停下，你循着铃声找过去"
    static let ringingRowTitle = "正在响铃…"
    static let supportRowTitle = "联系客服"
    /// 「不是紧急求助」打头：它和紧急按钮并排，工单不是即时通道（同 `SupportTicketCopy.notice`）。🔴 不承诺回复时限（负责人 2026-11-04）。
    static let supportRowSubtitle = "不是紧急求助，工作人员会稍后查看"
    static let supportSubmittedTitle = "已提交"
    static let supportSubmitted = "工作人员会稍后查看"
    static let supportFailed = "没有提交成功，再点一次重试"
    /// 跑步中登录已过期（#437）：暂停 / 响铃 / 联系客服都要带登录凭证调云端，按下去必然 401。
    /// 不叫人重试 —— 重试一个必然失败的请求，对一只手握着引导绳的人是纯负担。
    static let cloudRowSessionExpiredSubtitle = "登录已过期，暂时用不了"
    /// 固定内容：跑步中一只手握着引导绳，填不了表（design.md D5）。
    static let supportTicketContent = "跑步中，陪跑员请求客服联系。"
    static let emergencyTitle = "长按 3 秒，紧急求助"
    /// 🔴 不承诺任何人已收到（V6）。当前只附带陪跑员自己这台手机的位置（`locate` 取的是本机）。
    static let emergencySubtitle = "求助会附带你的当前位置"
    static func emergencyHolding(remaining: Int) -> String { "继续按住，还剩 \(remaining) 秒" }
    static let emergencyAccessibilityHint = "双击会先弹出确认框，确认后才发出"
    /// 登录已过期那一档（#381）。标题用 `EmergencySafetyCopy.homeCallTitle`「紧急呼叫」——
    /// 「紧急求助」在本 App 里专指云端链路，这一按只是打电话（`AGENTS.md` §6）。
    static let localCallSessionExpiredSubtitle = "登录已过期，App 不会代你发送求助"
    static let dismiss = "没事了，继续跑"

    static let navButtonLabel = "求助与安全"
    /// 不点名「紧急求助」：登录过期时面板里那一枚是本地拨号「紧急呼叫」（#381），同一屏不许两个词混用（§6）。
    static let navButtonHint = "打开求助面板：暂停、让对方手机响、联系客服，紧急情况也从这里处理"
}

// MARK: - 提示条

enum VolunteerRunTip: Equatable {
    case separated, runnerBatteryLow, weakLocation

    /// 走散提示显示多久。现有 `ESCORT_DISTANCE_ALERT` 是一次性事件、没有「已恢复」（V7），
    /// 所以跟前台横幅一样按时间收起，不自己算距离（design.md D3）。
    static let separationDisplay: TimeInterval = 60
    static let weakAccuracyMeters: Double = 50
    static let weakSustain: TimeInterval = 20

    /// 同一时刻只显示优先级最高的一条（08 §五）。
    static func resolve(separationAlertAt: Date?, runnerBatteryLow: Bool, weakLocationSince: Date?, now: Date) -> Self? {
        if let at = separationAlertAt, now.timeIntervalSince(at) < separationDisplay { return .separated }
        if runnerBatteryLow { return .runnerBatteryLow }
        if let since = weakLocationSince, now.timeIntervalSince(since) >= weakSustain { return .weakLocation }
        return nil
    }

    /// 本机定位精度的持续判定：精度差于阈值时记下开始时刻，恢复就清掉。`nil` 精度不改变状态。
    static func weakSince(previous: Date?, accuracy: Double?, now: Date) -> Date? {
        guard let accuracy else { return previous }
        return accuracy > weakAccuracyMeters ? (previous ?? now) : nil
    }
}

struct VolunteerRunTipBar: View {
    let tip: VolunteerRunTip
    let name: String

    private var copy: (title: String, body: String) {
        switch tip {
        case .separated: return (VolunteerRunCopy.separatedTitle(name), VolunteerRunCopy.separatedBody)
        case .runnerBatteryLow: return (VolunteerRunCopy.batteryLowTitle(name), VolunteerRunCopy.batteryLowBody)
        case .weakLocation: return (VolunteerRunCopy.weakLocationTitle, VolunteerRunCopy.weakLocationBody)
        }
    }

    private var colors: (background: Color, foreground: Color) {
        switch tip {
        case .separated: return (AppColors.Flow.helpBackground, AppColors.Flow.helpText)
        case .runnerBatteryLow: return (AppColors.Flow.warmCard, AppColors.Flow.warmCardTitle)
        case .weakLocation: return (AppColors.Flow.surfaceSubtle, AppColors.Flow.primaryText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(copy.title).flowFont(FlowV2Fonts.callout(bold: true))
            Text(copy.body).flowFont(FlowV2Fonts.subhead())
        }
        .foregroundColor(colors.foreground)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(colors.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("volunteerRunTipBar")
    }
}

/// 跑步页头卡下面那**一条**提示：#227 的两条（跑者求助已确认 / 收不到跑者位置）与本变更的三条合成一个队列。
///
/// 顺序：已确认的求助（他还在求助，只是有人接手了）> 走散 > 收不到跑者位置 > 跑者电量低 > 本机定位弱。
/// 走散排在「收不到位置」前面：走散说的是「能定位但太远」，是更具体、更要立刻处理的那一个。
enum VolunteerRunningNotice: Equatable {
    /// 头卡自带的那一条（`VolunteerRunningHero.notice`）。
    case hero
    case tip(VolunteerRunTip)

    static func resolve(isPeerAlertAcknowledged: Bool, heroHasNotice: Bool, tip: VolunteerRunTip?) -> Self? {
        if isPeerAlertAcknowledged, heroHasNotice { return .hero }
        if tip == .separated { return .tip(.separated) }
        if heroHasNotice { return .hero }
        return tip.map { .tip($0) }
    }
}

// MARK: - 耳机语音播报开关

enum VolunteerRunVoiceBroadcast {
    /// 本地设置，跨订单保留，默认关（08 §二）。
    static let defaultsKey = "volunteerRunVoiceBroadcastEnabled"
}

// 开关本身在 `VolunteerRunningCards.swift`（#972 改成卡片后挪过去，这个文件到了行数上限）。

// MARK: - 跑步中求助面板（V5 / V6）

enum VolunteerSupportRequestState: Equatable { case idle, submitting, submitted, failed }

/// 面板底部那枚红色按钮按下去去哪。与跑者端 `BlindHomeSOSMode.localCallSessionExpired` 同构（#376 / #381）。
enum VolunteerRunEmergencyMode: Equatable {
    /// 现有云端链路：长按 3 秒直发，轻点与读屏双击弹 §6 锁定文案的确认框。
    case cloud
    /// 跑步中登录已过期（`AppState.isSessionExpiryDeferred`）：本地拨号 120 / 110，**绝不调求助接口**。
    /// 云端那条路此刻本来就发不出去（`EmergencyCoordinator.blockCloudSOSForExpiredSession`），
    /// 留着它只会让陪跑员按完、确认完、等完，才听到「请直接拨打120或110」。
    case localCallSessionExpired

    static func resolve(isSessionExpired: Bool) -> Self {
        isSessionExpired ? .localCallSessionExpired : .cloud
    }
}

/// 跑步中右上角「求助」打开的面板。**其他状态的「求助」不走这里**（它们在 v2 页面上本地拨号）。
///
/// 🔴 紧急按钮：长按 3 秒直接走现有云端链路；轻点与读屏双击弹 `AGENTS.md` §6 锁定文案的确认框。
/// 与跑者端求助中心同一套手势（`safetyLongPress`）。**不给读屏「立即求助」自定义动作**：
/// V6 要求读屏走确认框。陪跑员没有撤销入口（§6），所以不走可撤回的倒计时（design.md D4）。
struct VolunteerRunHelpPanel: View {
    @ObservedObject var coordinator: EmergencyCoordinator
    let runnerName: String
    let isPaused: Bool
    let isTogglingPause: Bool
    let supportState: VolunteerSupportRequestState
    /// 后端 `ringingUntil`。之前这一行不可点（同汇合期的响铃按钮）。
    let ringingUntil: Date?
    /// `AppState.isSessionExpiryDeferred`。判据只在 `VolunteerRunEmergencyMode.resolve`。
    let isSessionExpired: Bool
    let onPause: () -> Void
    let onRing: () -> Void
    let onContactSupport: () -> Void
    let onEmergency: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsConfirm = false
    @State private var pressStartedAt: Date?
    @State private var showsLocalCall = false

    private var emergencyMode: VolunteerRunEmergencyMode { .resolve(isSessionExpired: isSessionExpired) }

    /// 暂停 / 响铃 / 联系客服三行的副标题（#437）。登录过期时三行一律不可按，说同一句话。
    static func cloudRowSubtitle(normal: String, isSessionExpired: Bool) -> String {
        isSessionExpired ? VolunteerRunCopy.cloudRowSessionExpiredSubtitle : normal
    }

    static func supportRowSubtitle(state: VolunteerSupportRequestState, isSessionExpired: Bool) -> String {
        if state == .submitted { return VolunteerRunCopy.supportSubmitted }
        return cloudRowSubtitle(
            normal: state == .failed ? VolunteerRunCopy.supportFailed : VolunteerRunCopy.supportRowSubtitle,
            isSessionExpired: isSessionExpired
        )
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // AX 档求助键钉底（#790）：原先排在滚动内容最后，AX5 下被前三张卡挤到屏幕外。读屏顺序不变。
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) { scrollingRows }
                            .padding(EdgeInsets(top: 24, leading: 24, bottom: 12, trailing: 24))
                    }
                    VStack(alignment: .leading, spacing: 12) { pinnedActions }
                        .padding(EdgeInsets(top: 8, leading: 24, bottom: 34, trailing: 24))
                }
                .accessibilityElement(children: .contain) // 不加的话下面的 identifier 会盖掉子元素的
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        scrollingRows
                        pinnedActions
                    }
                    .padding(EdgeInsets(top: 24, leading: 24, bottom: 34, trailing: 24))
                }
            }
        }
        .background(AppColors.Flow.surface)
        .emergencyConfirmationAlert(isPresented: $showsConfirm, audience: .volunteer) {
            dismiss()
            onEmergency()
        }
        .accessibilityIdentifier("volunteerRunHelpPanel")
    }

    /// 按下先收起面板：陪跑员接下来要抬头找人，回执（「正在响」/「对方可能没收到」）落在跑步页上。
    private var ringRow: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let isRinging = (ringingUntil ?? .distantPast) > context.date
            row(
                systemImage: "bell.and.waves.left.and.right.fill",
                title: isRinging ? VolunteerRunCopy.ringingRowTitle : VolunteerRunCopy.ringRowTitle(runnerName),
                subtitle: Self.cloudRowSubtitle(normal: VolunteerRunCopy.ringRowSubtitle, isSessionExpired: isSessionExpired),
                subtitleIsProblem: isSessionExpired,
                isBusy: false,
                isEnabled: !isRinging && !isSessionExpired,
                identifier: "volunteerRunHelpRing"
            ) {
                dismiss()
                onRing()
            }
        }
    }

    private var supportRow: some View {
        let submitted = supportState == .submitted
        return row(
            systemImage: submitted ? "checkmark.circle.fill" : "phone.circle.fill",
            title: submitted ? VolunteerRunCopy.supportSubmittedTitle : VolunteerRunCopy.supportRowTitle,
            subtitle: Self.supportRowSubtitle(state: supportState, isSessionExpired: isSessionExpired),
            subtitleIsProblem: !submitted && (supportState == .failed || isSessionExpired),
            isBusy: supportState == .submitting,
            isEnabled: !submitted && !isSessionExpired,
            identifier: "volunteerRunHelpSupport",
            action: onContactSupport
        )
    }

    private func row(
        systemImage: String,
        title: String,
        subtitle: String,
        subtitleIsProblem: Bool = false,
        isBusy: Bool,
        isEnabled: Bool = true,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if isBusy { ProgressView() } else { Image(systemName: systemImage).font(.system(size: 28)) }
                }
                .foregroundColor(AppColors.Flow.accent)
                .frame(width: 36)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .flowFont(FlowV2Fonts.headline())
                        .foregroundColor(AppColors.Flow.primaryText)
                    Text(subtitle)
                        .flowFont(FlowV2Fonts.subhead())
                        .foregroundColor(subtitleIsProblem ? AppColors.Flow.helpText : AppColors.Flow.secondaryText)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 72)
            .background(AppColors.Flow.surfaceSubtle, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy || !isEnabled)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private var emergencyButton: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let elapsed = pressStartedAt.map { context.date.timeIntervalSince($0) }
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.35), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: min(1, (elapsed ?? 0) / SafetyLongPress.duration))
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    // 不写「SOS」文字：固定字号过不了 Dynamic Type 审计（真机报过），而这里只是装饰。
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .bold))
                }
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(elapsed.map {
                        VolunteerRunCopy.emergencyHolding(remaining: max(1, Int((SafetyLongPress.duration - $0).rounded(.up))))
                    } ?? VolunteerRunCopy.emergencyTitle)
                        .flowFont((18, .heavy, .headline), monospacedDigit: true)
                    Text(VolunteerRunCopy.emergencySubtitle)
                        .flowFont((13, .regular, .footnote))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AppColors.ButtonPalette.helpPanelFill.opacity(pressStartedAt == nil ? 1 : 0.8))
            )
        }
        .safetyLongPress(
            onTap: { showsConfirm = true },
            onLongPress: {
                dismiss()
                onEmergency()
            },
            onPressingChanged: { pressStartedAt = $0 ? Date() : nil }
        )
        .disabled(coordinator.state.isBusy)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(VolunteerRunCopy.emergencyTitle)，\(VolunteerRunCopy.emergencySubtitle)")
        .accessibilityHint(VolunteerRunCopy.emergencyAccessibilityHint)
        // 读屏双击 = 确认框，不是直接发（V6）。显式挂上，不赌 SwiftUI 把激活映射到哪个手势。
        .accessibilityAction { showsConfirm = true }
        .accessibilityIdentifier("volunteerRunHelpEmergency")
    }

    /// 登录已过期那一档（#381）。拨号框弹在面板里，不在宿主里「先收起面板再弹」——
    /// 那样要在 sheet 收起动画和拨号框之间排时序，#376 就是因此没做。
    ///
    /// 没有长按、不经 §6 确认框：那句锁定文案说的是「进入求助状态」，这里什么状态都不会进入；
    /// 拨号框要选号码，本身就是一次确认。也不随 `coordinator.state.isBusy` 置灰 —— 拨号与协调器无关。
    private var localCallButton: some View {
        Button { showsLocalCall = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "phone.fill")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(EmergencySafetyCopy.homeCallTitle)
                        .flowFont((18, .heavy, .headline))
                    Text(VolunteerRunCopy.localCallSessionExpiredSubtitle)
                        .flowFont((13, .regular, .footnote))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 72)
            .background(AppColors.ButtonPalette.helpPanelFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(EmergencySafetyCopy.homeCallTitle)，\(VolunteerRunCopy.localCallSessionExpiredSubtitle)")
        .accessibilityHint(EmergencyCallContext.volunteerSessionExpired.accessibilityHint)
        .accessibilityIdentifier("volunteerRunHelpLocalCall")
        .emergencyCallOptionsDialog(isPresented: $showsLocalCall, context: .volunteerSessionExpired, primaryContact: nil)
    }
}

// 写在结构体外：`VolunteerRunHelpPanel` 的类型体已到 SwiftLint 上限（#488）。
extension VolunteerRunHelpPanel {
    @ViewBuilder
    private var scrollingRows: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(VolunteerRunCopy.helpTitle)
                .flowFont((24, .heavy, .title2))
                .foregroundColor(AppColors.Flow.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(VolunteerRunCopy.helpSubtitle)
                .flowFont(FlowV2Fonts.callout())
                .foregroundColor(AppColors.Flow.secondaryText)
        }
        .padding(.bottom, 8)

        if !isPaused {
            row(
                systemImage: "pause.circle.fill",
                title: VolunteerRunCopy.pauseRowTitle(runnerName),
                subtitle: Self.cloudRowSubtitle(normal: VolunteerRunCopy.pauseRowSubtitle, isSessionExpired: isSessionExpired),
                subtitleIsProblem: isSessionExpired,
                isBusy: isTogglingPause,
                isEnabled: !isSessionExpired,
                identifier: "volunteerRunHelpPause"
            ) {
                dismiss()
                onPause()
            }
        }
        ringRow
        supportRow
    }

    /// 紧急求助（或登录过期时的本地拨号）与「没事了，继续跑」。AX 档钉在面板底部。
    @ViewBuilder
    private var pinnedActions: some View {
        Group {
            switch emergencyMode {
            case .cloud: emergencyButton
            case .localCallSessionExpired: localCallButton
            }
        }
        .padding(.top, 4)

        // frame 要挂在 label 里面：挂在 Button 外面只撑大布局，不撑大点击区（真机审计报过 18pt）。
        Button { dismiss() } label: {
            Text(VolunteerRunCopy.dismiss)
                .flowFont(FlowV2Fonts.callout(bold: true))
                .foregroundColor(AppColors.Flow.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("volunteerRunHelpDismiss")
    }
}
