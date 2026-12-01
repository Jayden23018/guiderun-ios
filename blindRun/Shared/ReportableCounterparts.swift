import Combine
import SwiftUI

// MARK: - 按「这一单上能举报的人」举报（backend#1088，后端 #915）
//
// 订单上可能先后有几位陪跑员：接单后离开的、通话过没接成的。`counterpartUserId` 只指现在这一位，
// 所以订单页与陪跑员「离开过的单」改用 `GET /api/orders/{id}/reportable-counterparts`：
// 一位就直接进举报页，几位先选人，选中后照旧 `POST /api/reports`（`targetUserId` = 选中的人，`orderId` = 这一单）。
//
// 入口规则（`showsEntry`）：进页面先取一次。空列表（现在没有可举报的人）或 403 / 404（不是当事人）→ 隐藏；
// 取失败 → 仍显示，点了再取。点了之后弹层**一定会打开**：取不到就在弹层里说清楚、给重试，读屏用户不会碰到「点了没反应」。

enum ReportableCounterpartCopy {
    static let reportRunner = "举报跑者"
    static let pickerTitle = "举报谁"
    static let pickerPrompt = "这一单上和你有过交集的不止一位，选你要举报的那一位。"
    static let loading = "正在查这一单上可以举报的人"
    static let none = "现在没有可以举报的人。"
    static let retry = "重试"

    /// 取失败时的整句。原因按错误分类（`APIError.localizedMessage`）：只有手机确实没网才叫人检查网络，
    /// 服务器出问题时不让人去反复开关飞行模式（`APIError+ServerUnavailable.swift`）。
    static func failed(_ error: Error) -> String {
        "没拉到可以举报的人。" + ((error as? APIError) ?? .networkError(error)).localizedMessage
    }

    /// 读屏念法：掩码去星号（同 `BlockedUserResponse.spokenName`），后面接关系。
    static func spoken(_ counterpart: ReportableCounterpart) -> String {
        "\(counterpart.nameMasked.unmaskedForSpeech)，\(counterpart.relation.displayText)"
    }
}

@MainActor
final class ReportableCounterpartsModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded([ReportableCounterpart])
        /// 403 / 404：不是这一单的当事人，或订单不在了。
        case unavailable
        /// 关联值是要显示并朗读的整句（`ReportableCounterpartCopy.failed`）。
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    /// 入口显不显示。只在一次请求有了结果后才改：重新取的那一会儿入口不闪。
    @Published private(set) var showsEntry = false
    @Published var isPresented = false
    /// 选定的人。非 nil 时弹层画举报页。
    @Published private(set) var selected: CounterpartSafetyTarget?
    private(set) var orderId: Int64?
    /// 每发一次请求加一。回来时不是最新那一次就丢掉，过期的结果不盖掉较新的（预取与点击各发各的）。
    private var latestLoad = 0

    /// 进页面时取一次，只为决定入口显不显示。
    func prefetch(orderId: Int64, appState: AppState) async {
        await load(orderId: orderId, appState: appState)
    }

    /// 点「举报」。每次都重新取（契约：列出来的人一定能被受理，用最新的）。一位直接选中，几位留给用户选。
    func open(orderId: Int64, appState: AppState, speech: SpeechService?) async {
        selected = nil
        isPresented = true
        await load(orderId: orderId, appState: appState)
        switch phase {
        case .loaded(let list) where list.count == 1:
            choose(list[0])
        case .loaded(let list) where list.isEmpty:
            speech?.speak(ReportableCounterpartCopy.none)
        case .unavailable:
            speech?.speak(ReportableCounterpartCopy.none)
        case .failed(let message):
            speech?.speakError(message)
        case .idle, .loading, .loaded:
            break
        }
    }

    func choose(_ counterpart: ReportableCounterpart) {
        selected = CounterpartSafetyGate.target(userId: counterpart.userId, orderId: orderId)
    }

    private func load(orderId: Int64, appState: AppState) async {
        latestLoad += 1
        let thisLoad = latestLoad
        self.orderId = orderId
        phase = .loading
        let next: Phase
        do {
            // `CounterpartSafetyGate` 不收的 id（≤ 0）先滤掉：否则只剩它一位时弹层不念，几位里它那一行点了没反应。
            next = .loaded(try await appState.safety.reportableCounterparts(orderId: orderId).filter { $0.userId > 0 })
        } catch let error as APIError where Self.isNotParticipant(error) {
            next = .unavailable
        } catch let error as APIError where error.endsSession {
            next = .idle // 会话失效由全局出口转去登录页，这里不念、收起弹层
        } catch {
            next = .failed(ReportableCounterpartCopy.failed(error))
        }
        // 被取消（页面换了状态或关了）不算失败；不是最新那一次的结果也不要。
        guard !Task.isCancelled, thisLoad == latestLoad else { return }
        phase = next
        showsEntry = Self.showsEntry(next)
        if next == .idle { isPresented = false }
    }

    static func showsEntry(_ phase: Phase) -> Bool {
        switch phase {
        case .loaded(let list): return !list.isEmpty
        case .failed: return true
        case .idle, .loading, .unavailable: return false
        }
    }

    /// 契约：不是当事人 403 `ORDER_PERMISSION_DENIED`，订单不存在 404 `ORDER_NOT_FOUND`。错误体解不出时按状态码认。
    static func isNotParticipant(_ error: APIError) -> Bool {
        if let code = error.errorCode, code == .orderPermissionDenied || code == .orderNotFound { return true }
        if case .unknown(let statusCode) = error { return statusCode == 403 || statusCode == 404 }
        return false
    }
}

extension View {
    /// 举报弹层：选好人 → `UserReportView`；几位 → 选人；取不到 / 没有人 → 说明 + 重试。开关在 `model.isPresented`。
    func reportableCounterpartsSheet(model: ReportableCounterpartsModel) -> some View {
        modifier(ReportableCounterpartsSheet(model: model))
    }
}

private struct ReportableCounterpartsSheet: ViewModifier {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var speechService: SpeechService
    @ObservedObject var model: ReportableCounterpartsModel

    func body(content: Content) -> some View {
        content.sheet(isPresented: $model.isPresented) {
            if let target = model.selected {
                UserReportView(
                    target: target,
                    appState: appState,
                    speak: { speechService.speak($0) },
                    speakError: { speechService.speakError($0) }
                )
            } else {
                ReportableCounterpartPicker(model: model) {
                    guard let orderId = model.orderId else { return }
                    Task { await model.open(orderId: orderId, appState: appState, speech: speechService) }
                }
            }
        }
    }
}

/// 还没选定人时弹层里的那一屏：取的过程、几位里选一位、或取不到时的说明。
private struct ReportableCounterpartPicker: View {
    @ObservedObject var model: ReportableCounterpartsModel
    let retry: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content
                    Button(UserSafetyCopy.close) { dismiss() }
                        .buttonStyle(NeutralButtonStyle())
                        .accessibilityIdentifier("reportableCounterpartsClose")
                }
                .padding(20)
                .readableContentColumn()
            }
            .navigationTitle(ReportableCounterpartCopy.pickerTitle)
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityIdentifier("reportableCounterpartsSheet")
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(ReportableCounterpartCopy.loading)
        // 一位时通常已直接进举报页；点击那次的结果被较新的预取顶掉时才会停在这里，照样能点。
        case .loaded(let list) where !list.isEmpty:
            if list.count > 1 { message(ReportableCounterpartCopy.pickerPrompt, color: AppColors.textSecondary) }
            ForEach(list) { counterpart in
                FlowActionButton(
                    counterpart.displayText,
                    style: .ghost,
                    accessibilityLabel: ReportableCounterpartCopy.spoken(counterpart),
                    accessibilityHint: UserSafetyCopy.reportHint
                ) {
                    model.choose(counterpart)
                }
                .accessibilityIdentifier("reportableCounterpartRow")
            }
        case .loaded, .unavailable:
            message(ReportableCounterpartCopy.none, color: AppColors.textPrimary)
        case .failed(let text):
            message(text, color: AppColors.destructive)
            PrimaryButton(ReportableCounterpartCopy.retry, action: retry)
                .accessibilityIdentifier("reportableCounterpartsRetry")
        }
    }

    private func message(_ text: String, color: Color) -> some View {
        Text(text)
            .font(AppFonts.body())
            .foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
