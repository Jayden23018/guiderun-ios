// Combine 只为 `ObservableObject` / `@Published`（工程开了 MemberImportVisibility）。不做订阅。
import Combine
import CoreLocation
import SwiftUI

// MARK: - 订单页 v8 ⑦ 陪跑中 / ⑧ 已完成（#968）
//
// 版式定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`（2026-12-01 整屏版）；内容与数据退路仍按
// `docs/ui/mockups/blind-run-finish-v8-20261112/DECISION.md`。
// 开跑后不再是「地图 + 抽屉」：整屏一种底色，数字直接压在页底上，两屏的数字在同一个位置。
// 出发 / 已到达仍走 `BlindOrderTrackingView`。

extension BlindRunPhase {
    /// 这一幕走 v8 卡片页。倒计时那三秒还在地图页上（订单状态仍是「已到达」）。
    var usesRunCardsPage: Bool {
        switch self {
        case .running, .finished:
            return true
        case .beforeRun, .countdown:
            return false
        }
    }
}

enum BlindRunCardsCopy {
    static let runningTitle = "陪跑中"
    static let finishedTitle = "跑完了"
    static let distanceUnit = "公里"
    static let durationLabel = "用时"
    static let paceLabel = "每公里配速"

    /// 副标题前半句：和谁一起。`name` 是上屏的掩码名。
    static func companion(name: String?) -> String {
        "和\(name?.nilIfBlank ?? "陪跑员")一起"
    }

    /// 陪跑员卡第二行。`count` 已含本单（`OrderDetailResponse.completedTogetherCount`），`nil` 或 0 不说次数。
    static func togetherLine(count: Int?) -> String? {
        guard let count, count > 0 else { return nil }
        return "你们第 \(count) 次一起跑"
    }

    /// 彩色卡还没有里程时盖在上面的两行字。陪跑中不说「刚开跑」：中途重进这一页、第一次数据还没回来时也是这两行。
    static func waitingTitle(isFinished: Bool) -> String {
        isFinished ? "稍等一下" : "已开跑"
    }

    static func waitingBody(isFinished: Bool) -> String {
        isFinished ? "这次的里程、用时和配速正在获取。" : "跑出一段路后，这里显示里程、用时和配速。"
    }

    /// 计划进度卡。`plan` 是「5 公里」「800 米」。
    static func planTitle(_ plan: String) -> String { "计划跑 \(plan)" }
    static let planReached = "已跑到"

    static func planSpoken(plan: String, progress: String?) -> String {
        guard let progress else { return planTitle(plan) }
        return progress == planReached ? "\(planTitle(plan))，已经跑到" : "\(planTitle(plan))，已跑 \(progress)"
    }

    /// 本月累计那一行。`summary` 取首页「本月锻炼」同一份数据。
    static func monthLine(_ summary: BlindHomeRunSummary) -> String {
        "\(summary.period) \(summary.headline)"
    }
}

enum BlindRunCardsMetrics {
    /// 里程、用时、配速的字号在 `RunScreenMetrics`（2026-12-01 整屏版）。
    /// 系统字体大字号一行比字号高出的上下留白，各收回这么多（96pt 里程，约字号的 8%）。
    static let distanceLineTrim: CGFloat = 8
    static let waitingTitleFont: (CGFloat, Font.Weight, Font.TextStyle) = (44, .bold, .largeTitle)
    static let waitingBodyFont: (CGFloat, Font.Weight, Font.TextStyle) = (17, .regular, .body)
    /// 页面左右 16、白卡圆角 20（跑步详情仍用）、陪跑中行间距 14、已完成行间距 10、路线小图高 84。
    static let pagePadding: CGFloat = 16
    static let cardCornerRadius: CGFloat = 20
    static let runningGap: CGFloat = 14
    static let finishedGap: CGFloat = 10
    static let routeHeight: CGFloat = 84
    static let routeCornerRadius: CGFloat = 16
}

/// 陪跑中与已完成共用的同一个页面：顶栏 → 标题 → 彩色卡 → 调用方给的卡片 → 结果面 → 底栏。
///
/// 两屏走同一个视图分支，彩色卡的身份不变：从陪跑中到跑完，卡片原地由青绿变绿，数字不跳位置。
struct BlindRunCardsPage<TopBar: View, Cards: View, Footer: View>: View {
    let isFinished: Bool
    /// 上屏的陪跑员名（带掩码）。
    let partnerName: String?
    /// 念出来的陪跑员名（`volunteerNameForSpeech`）。
    let partnerSpokenName: String
    let stats: TrackStats?
    var isLocationFresh = true
    var isLiveSharing = false
    /// 订单上的计划里程（米）。`nil` = 没填，计划进度卡不出现。
    var plannedDistanceMeters: Int?
    let topBar: TopBar
    let bottom: OrderFlowBottomActions
    /// 点卡片下面的空白 = 按一次主按钮（陪跑中「听当前状态」）。`nil` = 空白不可点。
    var onTapBlank: (() -> Void)?
    /// 陪跑员请求结束、在等跑者确认安全时的确认卡（#902）。排在彩色卡前面，读屏从标题往下第一个就是它。
    var finishSafetyCard: BlindFinishSafetyCard?
    /// ⑧ 副标题后半句「今天 7:02 – 7:44」（#970）。`nil` = 还没拿到或拿不到，副标题只写「和陈*一起」。
    var finishedTimeRange: (display: String, spoken: String)?
    /// 彩色卡下面的卡片（已完成：路线、陪跑员、评价、本月累计）。
    @ViewBuilder let cards: () -> Cards
    /// 「刚才那一下的结果」、Mock 调试区。
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        // 骨架与陪跑员端跑步中 / 跑完了共用（`RunCardsScaffold`，#972）。
        RunCardsScaffold(
            gap: gap, isFinished: isFinished, topBar: topBar, bottom: bottom,
            centersContent: !isFinished, onTapBlank: onTapBlank, header: header
        ) {
            if let finishSafetyCard { finishSafetyCard }
            BlindRunHeroCard(stats: stats, isFinished: isFinished)
                .accessibilityIdentifier("blindRunCardsHero")
            if !isFinished {
                BlindRunPlanCard(plannedMeters: plannedDistanceMeters, stats: stats)
                    .accessibilityIdentifier("blindRunCardsPlan")
                shareStatusCard
            }
            cards()
            footer()
        }
    }

    /// 卡与卡的间距：陪跑中 14，已完成 10（标题到彩色卡两屏都是 14，彩色卡因此在同一个位置）。
    private var gap: CGFloat {
        isFinished ? BlindRunCardsMetrics.finishedGap : BlindRunCardsMetrics.runningGap
    }

    // MARK: - 标题

    private var header: some View {
        // 念法沿用 v7 那两句（「和陈一起跑步中」「跑完了，和陈一起」），不念掩码星号。
        let spokenTitle = BlindTrackingDrawerCopy.title(
            status: isFinished ? .completed : .inProgress,
            name: partnerSpokenName,
            meetSpot: nil
        ) ?? (isFinished ? BlindRunCardsCopy.finishedTitle : BlindRunCardsCopy.runningTitle)
        let freshness = isLocationFresh ? BlindRunCopy.locationFresh : BlindRunCopy.locationStale
        let times = isFinished ? finishedTimeRange : nil
        // 定稿图：陪跑中「和陈*一起 · ● 定位正常」，已完成「和陈*一起 · 今天 7:02 – 7:44」。
        return RunCardsHeader(
            title: isFinished ? BlindRunCardsCopy.finishedTitle : BlindRunCardsCopy.runningTitle,
            companion: BlindRunCardsCopy.companion(name: partnerName) + (times.map { " · \($0.display)" } ?? ""),
            isLocationFresh: isFinished ? nil : isLocationFresh
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isFinished ? spokenTitle + (times.map { "，\($0.spoken)" } ?? "") : "\(spokenTitle)。\(freshness)")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("blindOrderFlowStatusCard")
    }

    // MARK: - ⑦ 行程分享状态

    /// 只显示状态、不可点：跑步中开 / 关分享还没有拍过板（见 `blindActiveRunSafetyHubSheet` 的 `offersLiveShare`）。
    private var shareStatusCard: some View {
        Text("\(BlindTrackingDrawerCopy.shareRowTitle)：\(isLiveSharing ? BlindTrackingDrawerCopy.shareOn : BlindTrackingDrawerCopy.shareOff)")
            .flowFont(FlowV2Fonts.callout())
            .foregroundColor(RunScreenPalette.label)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .accessibilityIdentifier("blindOrderTrackingShareStatus")
    }
}

// MARK: - ⑧ 副标题的时段

/// ⑧ 副标题「今天 7:02 – 7:44」那一段（#970）。订单详情没有开跑 / 结束时刻，取跑后记录（`RunRecordServing.record(orderId:)`）。
///
/// 刚跑完那一刻跑后记录多半还在 `GENERATING`，清洗后的 `runStartedAt` / `runEndedAt` 这时是 null，
/// 而 `service.startedAt`（进入 `IN_PROGRESS`）与 `service.completedAt` 照给 —— 所以各退一步用它们，
/// 一次拉取就够，不轮询。开始一端与跑后详情页同一个取法（`RunnerRunRecordContent`）。
/// 拉取失败静默：副标题退回「和陈*一起」，页面其余部分不受影响。
@MainActor
final class BlindRunFinishTimesModel: ObservableObject {
    @Published private(set) var range: (display: String, spoken: String)?
    private var loadedOrderId: Int64?

    func load(orderId: Int64, runRecord: any RunRecordServing) async {
        guard loadedOrderId != orderId, let record = try? await runRecord.record(orderId: orderId) else { return }
        loadedOrderId = orderId
        range = NotificationHistoryTime.range(
            start: record.runStartedAt ?? record.service.startedAt,
            end: record.runEndedAt ?? record.service.completedAt
        )
    }
}

// MARK: - ⑧ 已完成页彩色卡下面的几张卡

/// 路线小图 → 陪跑员与「设为固定搭档」→「这次陪跑怎么样」→ 本月累计。
///
/// 陪跑员与评价两节就是跑者跑步详情那两块（`RunnerRunRecordFeedbackSections.swift`），同一个 view model、
/// 同一套五档评价；2026-11-12 起当页放，改 11-07「评价只在跑步详情」。本月累计与首页「本月锻炼」读写同一份缓存。
/// 四块各自查各自的，失败都静默：对应那一块不出现，不挡三个数字。
struct BlindRunFinishedCards: View {
    let order: OrderDetailResponse
    let track: OrderTrackResponse?

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var speechService: SpeechService
    @StateObject private var feedback = RunnerRunFeedbackViewModel()
    @StateObject private var homeRunModel = BlindHomeIdleModel()

    var body: some View {
        VStack(alignment: .leading, spacing: BlindRunCardsMetrics.finishedGap) {
            // 这一单为什么结束、接下来可以做什么（#1021）。原因不详（旧单）时不出现，页面与之前一样。
            if let copy = order.blindCloseReasonCopy {
                BlindCloseReasonNote(copy: copy)
            }
            BlindRunCardsRouteMap(track: track)
            BlindRunPartnerCard(
                feedback: feedback,
                orderId: order.orderId,
                togetherLine: BlindRunCardsCopy.togetherLine(count: order.completedTogetherCount)
            )
            RunnerRunRecordReviewSection(feedback: feedback, titleInsideCard: true)
            if let summary = homeRunModel.snapshot.summary {
                Text(BlindRunCardsCopy.monthLine(summary))
                    .flowFont(FlowV2Fonts.callout())
                    .foregroundColor(AppColors.Flow.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    // 定稿图：这一行离评价卡 8，比卡间距少 2。
                    .padding(.top, 8 - BlindRunCardsMetrics.finishedGap)
                    .accessibilityLabel(summary.spokenText)
                    .accessibilityIdentifier("blindRunCardsMonthLine")
            }
        }
        // 四块一开始可能都是空的，而 `.task` 挂在空视图上不触发（记忆 `task-on-empty-view-never-fires`）。
        .frame(maxWidth: .infinity, minHeight: 1, alignment: .top) // guard:allow small-touch-target 占位，不是触达目标
        .task(id: order.orderId) {
            feedback.configure(appState: appState, speech: speechService)
            await feedback.load(order: order)
            await homeRunModel.refresh(appState: appState)
        }
    }
}

/// ⑧ 已完成页顶上的两句：发生了什么、现在可以做什么。一个读屏元素，紧跟在「跑完了」那张彩色卡后面念。
struct BlindCloseReasonNote: View {
    let copy: BlindCloseReasonCopy

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(copy.reason)
                .flowFont(FlowFonts.rowValue())
                .foregroundColor(AppColors.Flow.primaryText)
            Text(copy.nextStep)
                .flowFont(FlowV2Fonts.callout())
                .foregroundColor(AppColors.Flow.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(copy.spoken)
        .accessibilityIdentifier("blindRunCardsCloseReason")
    }
}

// MARK: - ⑧ 已完成页的路线小图

/// 整条路线的缩略图。装饰、不可交互：里程和用时卡片里都有文字版；要细看进跑步详情。
/// 轨迹不足两个点、或所有点重合时不占位置。
///
/// 🔴 配置照跑步记录列表小图（`RunRecordListMap`）：缩放级别按路线外框和地图实际尺寸算好再传进去
/// （`RouteMapFraming`，#1004），折线不标 `isPrimary`，不走 `AMapContainer` 的自动取景。
/// 自动取景在小图上不生效：84pt 高的扁图上只看得到一段路线（负责人 2026-11-12 装机第三轮）。
/// 宽度要等排版才知道，所以包一层 `GeometryReader`，拿到宽度再建地图。
struct BlindRunCardsRouteMap: View {
    let track: OrderTrackResponse?

    /// 起终点圆点以坐标为中心画，四边让出整个圆点再留几点空（同 `RunRecordListMap.routePadding`）。
    static let routePadding: CGFloat = 16

    var body: some View {
        if let coordinates = track?.primaryRouteCoordinates, coordinates.count >= 2,
           RunRouteShape.hasExtent(coordinates.map { RunLatLng(lat: $0.latitude, lng: $0.longitude) }) {
            GeometryReader { proxy in
                if proxy.size.width > 0 {
                    Self.map(coordinates, size: proxy.size)
                }
            }
            .frame(height: BlindRunCardsMetrics.routeHeight)
            .clipShape(RoundedRectangle(cornerRadius: BlindRunCardsMetrics.routeCornerRadius, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// 地图本身，抽成静态函数好让单测直接读缩放级别（同 `RunRecordListMap.map`）。
    static func map(_ coordinates: [CLLocationCoordinate2D], size: CGSize) -> MapViewWrapper {
        let center = RouteMapFraming.center(of: coordinates)
        return MapViewWrapper(
            centerCoordinate: center,
            showsUserLocation: false,
            annotations: [
                MapAnnotationItem(
                    id: "cards-route-start", coordinate: coordinates.first ?? center, title: nil, subtitle: nil,
                    kind: .runEndpoint(isStart: true, compact: true)
                ),
                MapAnnotationItem(
                    id: "cards-route-end", coordinate: coordinates.last ?? center, title: nil, subtitle: nil,
                    kind: .runEndpoint(isStart: false, compact: true)
                )
            ],
            polylines: [
                MapPolylineItem(id: "cards-route-outline", coordinates: coordinates, routeStyle: .outline),
                MapPolylineItem(id: "cards-route", coordinates: coordinates, routeStyle: .pace(indexes: [], fractions: [0]))
            ],
            zoomLevel: RouteMapFraming.zoomLevel(fitting: coordinates, in: size, padding: routePadding),
            tracksUserLocation: false,
            animatesCenterChanges: false,
            isDecorative: true,
            mutedBasemap: true
        )
    }
}
