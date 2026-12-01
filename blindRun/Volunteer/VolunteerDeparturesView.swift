import Combine
import SwiftUI

// 「离开过的订单」列表与首页入口（#1035，后端 #1045 `GET /api/orders/departures`）。设计稿 D4 / E1。

enum VolunteerDeparturesCopy {
    static let title = "离开过的订单"
    static let empty = "还没有离开过的订单。"
    static let failed = "没拉到离开记录。"
    static let retry = "重试"
    static let footnote = "只记录你离开那一刻的情况，订单之后怎样这里看不到。"
    static let entryHint = "查看你取消过、或被系统换掉的订单"

    static func rowSubtitle(_ departure: VolunteerDepartureResponse) -> String {
        "\(VolunteerDepartureCopy.shortReason(for: departure.reason)) · \(VolunteerDepartureCopy.shortOutcome(orderClosed: departure.orderClosed))"
    }

    /// 第一行：原定开跑时间；没有时退到离开时间。
    static func rowTitle(_ departure: VolunteerDepartureResponse) -> String {
        let date = departure.plannedStartTime?.nilIfBlank?.backendTimestamp ?? departure.departedAt.backendTimestamp
        guard let date else { return VolunteerDepartureCopy.unnamedOrder }
        return "\(DateFormatter.aidRunDisplayMonthDayWeekday.string(from: date)) \(DateFormatter.aidRunDisplayClock.string(from: date))"
    }
}

/// 列表分页与首页「有没有记录」共用。首页只拉一条（`size = 1`），列表每页 10 条。
@MainActor
final class VolunteerDeparturesModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, failed }

    static let pageSize = 10

    @Published private(set) var items: [VolunteerDepartureResponse] = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isLoadingMore = false
    private(set) var isLastPage = false
    private var nextPage = 0
    /// 下拉刷新换了一批数据后，还在路上的「加载下一页」结果作废，免得接到新列表后面出现重复行。
    private var generation = 0

    /// 首页入口：只问第一条在不在。每次回到首页都重问（刚离开的第一单要马上出现入口），只拉一条。
    /// 失败保留上一次的结果，不闪掉已经出现的入口。
    func loadPresence(appState: AppState) async {
        do {
            let page = try await appState.orders.departures(page: 0, size: 1)
            items = page.content
            phase = .loaded
        } catch {
            if phase != .loaded { phase = .failed }
        }
    }

    func reload(appState: AppState) async {
        generation += 1
        // 已有内容时下拉刷新不把整页换成转圈。
        if items.isEmpty { phase = .loading }
        nextPage = 0
        isLastPage = false
        do {
            let page = try await appState.orders.departures(page: 0, size: Self.pageSize)
            items = page.content
            nextPage = 1
            // 契约里 `last` 可缺：缺时按「不满一页 = 最后一页」判。
            isLastPage = page.last ?? (page.content.count < Self.pageSize)
            phase = .loaded
        } catch {
            phase = .failed
        }
    }

    /// 滑到最后一行时调。失败不清已有内容；那一行重新出现在屏幕上时再试，或下拉刷新。
    func loadMore(appState: AppState) async {
        guard phase == .loaded, !isLastPage, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let started = generation
        do {
            let page = try await appState.orders.departures(page: nextPage, size: Self.pageSize)
            guard started == generation else { return }
            items.append(contentsOf: page.content)
            nextPage += 1
            isLastPage = page.last ?? (page.content.count < Self.pageSize)
        } catch {
            return
        }
    }
}

struct VolunteerDeparturesView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var speechService: SpeechService
    @StateObject private var model = VolunteerDeparturesModel()
    /// 每行的「举报跑者」（backend#1088）。点了才取：这张表里每一单他都接过，契约保证列得出跑者，
    /// 不为十行各预取一次；万一没有人（跑者已注销），弹层里会说清楚。
    @StateObject private var reportable = ReportableCounterpartsModel()

    var body: some View {
        List {
            switch model.phase {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("正在加载离开记录")
            case .failed:
                VStack(alignment: .leading, spacing: 12) {
                    Text(VolunteerDeparturesCopy.failed)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.textSecondary)
                    Button(VolunteerDeparturesCopy.retry) {
                        Task { await model.reload(appState: appState) }
                    }
                    .accessibilityIdentifier("volunteerDeparturesRetry")
                }
            case .loaded:
                if model.items.isEmpty {
                    Text(VolunteerDeparturesCopy.empty)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.textSecondary)
                        .accessibilityIdentifier("volunteerDeparturesEmpty")
                } else {
                    Section {
                        ForEach(model.items) { departure in
                            NavigationLink {
                                VolunteerDepartureView(departure: departure, showsHomeButton: false)
                            } label: {
                                row(departure)
                            }
                            // 看得见的人左滑；读屏用户在这一行的「操作」里选（不另加一枚按钮，整行仍是一个焦点）。
                            .swipeActions { Button(ReportableCounterpartCopy.reportRunner) { report(departure.orderId) } }
                            .accessibilityAction(named: Text(ReportableCounterpartCopy.reportRunner)) { report(departure.orderId) }
                            .onAppear {
                                if departure.id == model.items.last?.id {
                                    Task { await model.loadMore(appState: appState) }
                                }
                            }
                        }
                        if model.isLoadingMore {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    } footer: {
                        Text(VolunteerDeparturesCopy.footnote)
                            .font(AppFonts.caption())
                    }
                }
            }
        }
        .navigationTitle(VolunteerDeparturesCopy.title)
        .refreshable { await model.reload(appState: appState) }
        .task {
            if model.phase == .idle { await model.reload(appState: appState) }
        }
        .accessibilityIdentifier("volunteerDeparturesList")
        .reportableCounterpartsSheet(model: reportable)
    }

    private func report(_ orderId: Int64) {
        Task { await reportable.open(orderId: orderId, appState: appState, speech: speechService) }
    }

    private func row(_ departure: VolunteerDepartureResponse) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(VolunteerDeparturesCopy.rowTitle(departure))
                .font(AppFonts.body().weight(.semibold))
                .foregroundColor(AppColors.textPrimary)
            Text(VolunteerDeparturesCopy.rowSubtitle(departure))
                .font(AppFonts.caption())
                .foregroundColor(AppColors.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
