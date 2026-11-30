import SwiftUI

// 跑者取消订单的确认层（#1035，设计稿 `docs/ui/mockups/cancel-reason-and-departure-20261201/` A1 / A2）。
// 取代原来的系统 `confirmationDialog`：系统对话框塞不下 5 个原因，而且两端会长得不一样。

enum BlindCancelSheetCopy {
    static let title = "取消这次预约？"
    static let keep = "保留预约"
    static let cancel = "仍然取消"

    /// 标题下那一句。匹配中说「不会再找」；汇合态沿用 #682 那句；其余状态标题已经说清，不再加话。
    static func message(for status: RunOrderStatus?) -> String? {
        switch status {
        case .pendingMatch, .rematching:
            return "系统还在为你找陪跑员。取消后不会再找。"
        case .driverArrived:
            return BlindArrivalCancelCopy.confirmationMessage
        default:
            return nil
        }
    }
}

struct BlindCancelSheet: View {
    let status: RunOrderStatus?
    let isSubmitting: Bool
    let onKeep: () -> Void
    /// `nil` = 不说原因。
    let onCancelOrder: (OrderCancelReason?) -> Void

    @State private var choosingReason = false
    @State private var showDispatchAlgorithmNotice = false

    var body: some View {
        // 外层 `ScrollView`：最大字号下半屏放不下，理由同 `VolunteerCancelSheet`。
        ScrollView {
            Group {
                if choosingReason {
                    CancelReasonStep(
                        reasons: CancelReasonCopy.reasons(forBlindRunner: true),
                        counterpart: "陪跑员",
                        isSubmitting: isSubmitting,
                        onBack: { choosingReason = false },
                        onCancel: onCancelOrder
                    )
                } else {
                    confirmStep
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableContentColumn()
        }
        .sheet(isPresented: $showDispatchAlgorithmNotice) {
            NavigationStack {
                DispatchAlgorithmNoticeView()
            }
        }
    }

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(BlindCancelSheetCopy.title)
                .font(AppFonts.title())
                .accessibilityAddTraits(.isHeader)

            if let message = BlindCancelSheetCopy.message(for: status) {
                Text(message)
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 默认动作是保留（藏青），「仍然取消」是灰字。**不用红色**：红只给求助。
            FlowActionButton(
                BlindCancelSheetCopy.keep,
                style: .primary,
                accessibilityHint: "关掉这一层，预约保留"
            ) {
                onKeep()
            }
            .accessibilityIdentifier("blindCancelSheetKeep")

            Button { choosingReason = true } label: {
                Text(BlindCancelSheetCopy.cancel)
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityHint("下一步选取消原因")
            .accessibilityIdentifier("blindCancelSheetConfirm")

            // 法规要求的「匹配规则说明」（原在取消确认对话框里，理由见 `BlindOrderStatusView` 旧注释 / 设计稿 §3.5）。
            // 只在被算法排序的两态出现；排在破坏性动作之后，读屏先念完取消再念说明。
            if status?.offersDispatchAlgorithmNotice == true {
                Button { showDispatchAlgorithmNotice = true } label: {
                    Text(DispatchAlgorithmNoticeCopy.entryTitle)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.primary)
                        .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(DispatchAlgorithmNoticeCopy.entryAccessibilityHint)
                .accessibilityIdentifier("blindCancelSheetAlgorithmNotice")
            }
        }
    }
}
