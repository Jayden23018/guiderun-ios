import SwiftUI

// MARK: - 弹层文案

extension VolunteerOrderFlowCopy {
    struct CancelSheetCopy: Equatable {
        let title: String
        /// 距开跑不足窗口（规则参数，默认 12 小时）时多出来的那一段。`nil` = 不显示。
        let lateNotice: String?
        let message: String
        /// 黄色主按钮**是「保留」**：这一屏的默认动作是不取消。
        let keep: String
        /// 灰色文字按钮。**不用红色** —— 红在本 App 里只给紧急求助（设计交付文档 v3 §1.2）。
        let cancel: String
    }
    // 跑步中那套确认文案（#653）已随跑步中取消入口删掉（#962，负责人 11-12「整个删掉」）。
}

// MARK: - 「取消这次陪跑？」底部弹层

/// 设计交付文档 v3 §5 的取消确认层（草图 `png/04-取消迟到爽约.png` 左一）。
///
/// 从 `confirmationDialog` 换成弹层的理由是**版位**：系统对话框把两个选项排成等宽两枚按钮，
/// 而这一屏的默认动作明确是「不取消」——黄色主按钮给「保留这次陪跑」，
/// 「仍然取消」是底下一行灰字。**不用红色**：实心红在本 App 里只给紧急求助（§1.2）。
///
/// 文案全部来自 `VolunteerOrderFlowCopy.cancelSheet(for:plannedStart:lateCancelWindowHours:)`，这里一个中文字面量都没有
/// —— 那一段里写着为什么窗口内那句话只说「会记一次临时取消」、不说任何后果。
struct VolunteerCancelSheet: View {
    let copy: VolunteerOrderFlowCopy.CancelSheetCopy
    let isSubmitting: Bool
    let onKeep: () -> Void
    /// 第二步点了哪个原因；`nil` = 不说原因（#1035）。
    let onCancelOrder: (OrderCancelReason?) -> Void

    /// 「仍然取消」之后进第二步选原因（#1035 方案 A）。第一步一字不改。
    @State private var choosingReason = false

    var body: some View {
        // 外面一层 `ScrollView`：弹层停在半屏（`.medium`）时，最大字号下标题会被顶出上沿、
        // 两枚按钮被挤到下沿外，读屏够不到「保留这次陪跑」（#463 的 AX5 截图里实测）。
        ScrollView {
            Group {
                if choosingReason {
                    CancelReasonStep(
                        reasons: CancelReasonCopy.reasons(forBlindRunner: false),
                        counterpart: "跑者",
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
    }

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(copy.title)
                .font(AppFonts.title())
                .accessibilityAddTraits(.isHeader)

            if let lateNotice = copy.lateNotice {
                Text(lateNotice)
                    .font(AppFonts.body())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("volunteerCancelSheetLateNotice")
            }

            Text(copy.message)
                .font(AppFonts.body())
                .foregroundColor(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            FlowActionButton(
                copy.keep,
                style: .primary,
                accessibilityHint: "关掉这一层，此订单仍然是你的"
            ) {
                onKeep()
            }
            .accessibilityIdentifier("volunteerCancelSheetKeep")

            Button { choosingReason = true } label: {
                Group {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text(copy.cancel)
                            .font(AppFonts.body())
                            .foregroundColor(AppColors.textSecondary)
                    }
                }
                // 灰字按钮也要够得着：64pt 是本仓库盲人端的最小触达（低视力志愿者同样受益）。
                .frame(maxWidth: .infinity, minHeight: 64)
                .contentShape(Rectangle())
            }
            .disabled(isSubmitting)
            .accessibilityLabel(copy.cancel)
            .accessibilityHint("下一步选取消原因")
            .accessibilityIdentifier("volunteerCancelSheetConfirm")
        }
    }
}

#if DEBUG
#Preview("取消弹层 · 窗口内") {
    VolunteerCancelSheet(
        copy: VolunteerOrderFlowCopy.cancelSheet(
            for: .pendingAccept,
            plannedStart: Date().addingTimeInterval(3 * 3600),
            lateCancelWindowHours: RuleParams.fallback.lateCancelWindowHours
        ),
        isSubmitting: false,
        onKeep: {},
        onCancelOrder: { _ in }
    )
}

#Preview("取消弹层 · 还早") {
    VolunteerCancelSheet(
        copy: VolunteerOrderFlowCopy.cancelSheet(
            for: .scheduledConfirmed,
            plannedStart: Date().addingTimeInterval(72 * 3600),
            lateCancelWindowHours: RuleParams.fallback.lateCancelWindowHours
        ),
        isSubmitting: false,
        onKeep: {},
        onCancelOrder: { _ in }
    )
}
#endif
