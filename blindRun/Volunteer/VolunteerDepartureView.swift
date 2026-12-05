import SwiftUI

// 陪跑员「我是怎么离开的」（#1035，后端 #1045）。设计稿 `docs/ui/mockups/cancel-reason-and-departure-20261201/` D1–D3。
// 订单详情对离开的陪跑员是 403，这一页只用 `VolunteerDepartureResponse` 里离开那一刻的快照，
// 不显示跑者姓名、地点，也不说会不会记临时取消（接口不给，写了就是猜）。

enum VolunteerDepartureCopy {
    static let eyebrow = "已离开这一单"
    static let stepDetail = "你在这一步离开"
    static let departedAtLabel = "离开时间"
    static let plannedStartLabel = "原定开跑"
    static let backHome = "回到首页"
    static let backHomeHint = "关掉这一页，回到接单首页"
    static let unnamedOrder = "这一单"

    /// 深头大字：他是怎么离开的。文案表见设计稿底部。
    static func title(for reason: VolunteerDepartureReason) -> String {
        switch reason {
        case .volunteerCancelled: return "你取消了这次陪跑"
        case .departureNotConfirmed: return "临近开跑，你没有按时确认还会去"
        case .departureStalled: return "过了开跑时间还没出发"
        case .signalLost: return "出发后很久收不到你的位置"
        case .notArrivedInTime: return "出发后超时还没到集合点"
        case .accountSuspended: return "你的账号被平台停用，这一单已释放"
        case .unknown: return "你已不是这一单的陪跑员"
        }
    }

    /// 列表第二行前半句。
    static func shortReason(for reason: VolunteerDepartureReason) -> String {
        switch reason {
        case .volunteerCancelled: return "你取消了"
        case .departureNotConfirmed: return "没按时确认"
        case .departureStalled: return "没点出发"
        case .signalLost: return "联系不上"
        case .notArrivedInTime: return "超时没到"
        case .accountSuspended: return "账号停用"
        case .unknown: return "已离开"
        }
    }

    /// 这一单当时去了哪（`orderClosed`）。之后的结果后端不告诉他，所以只说那一刻。
    /// `orderClosed == true` 有两种成因（重新匹配次数用完被取消；离开时已不够一轮通话而结束成无人接单，后端 #1121），
    /// 契约要求客户端不据此说原因，所以只说「已结束」。
    static func outcome(orderClosed: Bool) -> String {
        orderClosed
            ? "这一单已经结束，不用你再陪跑了。"
            : "系统已为跑者重新找陪跑员，之后的结果不会再通知你。"
    }

    static func shortOutcome(orderClosed: Bool) -> String {
        orderClosed ? "这一单已结束" : "已转给别人"
    }
}

/// 离开结果页要画的全部东西。**纯值**，用例 `VolunteerDepartureTests`。
struct VolunteerDeparturePresentation: Equatable {
    let title: String
    /// 抽屉第一行：「12月3日 周三 7:00 的陪跑」；没有原定时间时「这一单」。
    let orderLine: String
    let outcome: String
    /// `nil` = 不画竖线（认不出当时的状态，画错比不画糟）。
    let stoppedStep: BlindOrderTimelineStep?
    let departedAtText: String?
    let plannedStartText: String?

    static func make(_ departure: VolunteerDepartureResponse) -> Self {
        let planned = departure.plannedStartTime?.nilIfBlank?.backendTimestamp
        let plannedText = planned.map {
            "\(DateFormatter.aidRunDisplayMonthDayWeekday.string(from: $0)) \(DateFormatter.aidRunDisplayClock.string(from: $0))"
        }
        let step: BlindOrderTimelineStep?
        if case .current(let current)? = departure.statusAtDeparture.blindOrderTimelinePosition {
            step = current
        } else {
            step = nil
        }
        return Self(
            title: VolunteerDepartureCopy.title(for: departure.reason),
            orderLine: plannedText.map { "\($0) 的陪跑" } ?? VolunteerDepartureCopy.unnamedOrder,
            outcome: VolunteerDepartureCopy.outcome(orderClosed: departure.orderClosed),
            stoppedStep: step,
            departedAtText: departure.departedAt.backendTimestamp.map(Self.monthDayClock),
            plannedStartText: planned.map(Self.monthDayClock)
        )
    }

    var headerAccessibilityLabel: String {
        "\(VolunteerDepartureCopy.eyebrow)。\(title)。\(orderLine)。\(outcome)"
    }

    var timeline: BlindOrderTimelineInput? {
        stoppedStep.map {
            BlindOrderTimelineInput(
                position: .stopped($0),
                details: [$0: VolunteerDepartureCopy.stepDetail],
                folds: false,
                vocabulary: .volunteer,
                roomy: true
            )
        }
    }

    private static func monthDayClock(_ date: Date) -> String {
        "\(DateFormatter.aidRunDisplayMonthDay.string(from: date)) \(DateFormatter.aidRunDisplayClock.string(from: date))"
    }
}

/// 只有返回的顶栏。这一单已经不是他的了：不放「···」，也不放求助胶囊（求助在接单首页照常有）。
struct VolunteerDepartureTopBar: OrderV7TopBar {
    let onBack: () -> Void

    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: BlindOrderTopBarMetrics.visibleSize, height: BlindOrderTopBarMetrics.visibleSize)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .padding((BlindOrderTopBarMetrics.hitSize - BlindOrderTopBarMetrics.visibleSize) / 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回")
            .accessibilityIdentifier("volunteerDepartureBackButton")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(minHeight: BlindOrderTopBarMetrics.hitSize)
    }
}

struct VolunteerDepartureView: View {
    let departure: VolunteerDepartureResponse
    /// 从订单页原地换过来时有「回到首页」；从列表点进来时没有，左上角返回列表。
    let showsHomeButton: Bool
    /// `nil` = 出栈回列表（列表页推进来的）。订单页原地显示时传订单页的关页。
    var onClose: (() -> Void)?

    @AccessibilityFocusState private var headerFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var speechService: SpeechService
    /// 「举报跑者」（backend#1088）：这一单的订单详情对他是 403，跑者 id 只能从能举报的人里拿。
    @StateObject private var reportable = ReportableCounterpartsModel()

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    private var presentation: VolunteerDeparturePresentation { .make(departure) }

    var body: some View {
        let presentation = presentation
        BlindOrderStageScaffold(
            topBar: VolunteerDepartureTopBar(onBack: close),
            eyebrow: VolunteerDepartureCopy.eyebrow,
            title: presentation.title,
            headerAccessibilityLabel: presentation.headerAccessibilityLabel,
            headerFocused: $headerFocused,
            headerIdentifier: .volunteerDeparture,
            place: presentation.orderLine,
            when: presentation.outcome,
            timeline: presentation.timeline,
            card: { EmptyView() },
            footer: {
                VStack(spacing: 16) {
                    infoBox(presentation)
                    if reportable.showsEntry { reportButton }
                }
            },
            bottom: {
                if showsHomeButton {
                    BlindOrderStageButton(
                        title: VolunteerDepartureCopy.backHome,
                        style: .solid,
                        accessibilityHint: VolunteerDepartureCopy.backHomeHint,
                        action: close
                    )
                    .accessibilityIdentifier("volunteerDepartureHomeButton")
                }
            }
        )
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { headerFocused = true }
        .reportableCounterpartsSheet(model: reportable)
        .task(id: departure.orderId) { await reportable.prefetch(orderId: departure.orderId, appState: appState) }
    }

    /// 与订单页举报按钮同一个样子（`CounterpartSafetyActions` 的 `.ghost`）。空列表、403 时不出现。
    private var reportButton: some View {
        FlowActionButton(
            ReportableCounterpartCopy.reportRunner,
            style: .ghost,
            accessibilityHint: UserSafetyCopy.reportHint
        ) {
            Task { await reportable.open(orderId: departure.orderId, appState: appState, speech: speechService) }
        }
        .accessibilityIdentifier("volunteerDepartureReportRunner")
    }

    @ViewBuilder
    private func infoBox(_ presentation: VolunteerDeparturePresentation) -> some View {
        let rows = [
            presentation.departedAtText.map { (VolunteerDepartureCopy.departedAtLabel, $0) },
            presentation.plannedStartText.map { (VolunteerDepartureCopy.plannedStartLabel, $0) },
        ].compactMap { $0 }
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider() }
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.0)
                            .flowFont(FlowV2Fonts.callout())
                            .foregroundColor(AppColors.Flow.secondaryText)
                        Spacer(minLength: 12)
                        Text(row.1)
                            .flowFont(FlowFonts.rowValue())
                            .foregroundColor(AppColors.Flow.primaryText)
                    }
                    .padding(.vertical, 13)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
            .background(AppColors.Flow.page)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 8)
            .accessibilityIdentifier("volunteerDepartureInfo")
        }
    }
}
