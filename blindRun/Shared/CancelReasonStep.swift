import SwiftUI

// 取消确认层的第二步：选一个预设原因（#1035，设计稿 `docs/ui/mockups/cancel-reason-and-departure-20261201/` A2 / A4）。
// 跑者端 `BlindCancelSheet` 与陪跑员端 `VolunteerCancelSheet` 共用。

enum CancelReasonCopy {
    static let title = "为什么取消？"
    static let back = "上一步"
    static let skip = "不说原因，直接取消"

    /// 契约：选的原因会写进对方收到的取消通知（「，原因：…」）。只说「会带上」，不说「已告诉」——
    /// 通知发没发到 App 不知道。
    static func explanation(counterpart: String) -> String {
        "选一个原因，\(counterpart)收到的取消通知里会带上这句。也可以不说。"
    }

    static func rowHint(counterpart: String) -> String {
        "取消，并在通知里告诉\(counterpart)这个原因"
    }

    /// 本角色能发的原因，顺序照契约。用错角色后端回 400，所以按前缀筛。
    static func reasons(forBlindRunner: Bool) -> [OrderCancelReason] {
        OrderCancelReason.allCases.filter { $0.isForBlindRunner == forBlindRunner }
    }
}

/// 每一行就是一个取消按钮：点下去立刻带这个原因取消。读屏一次点击完成，不用先选再找确认键（方案 A）。
struct CancelReasonStep: View {
    let reasons: [OrderCancelReason]
    /// 对方的称呼，「陪跑员」或「跑者」。
    let counterpart: String
    let isSubmitting: Bool
    let onBack: () -> Void
    /// `nil` = 不说原因。
    let onCancel: (OrderCancelReason?) -> Void

    /// 按「仍然取消」后那枚按钮已被换掉，读屏焦点没处落：钉到这一步的标题上。
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: onBack) {
                Label(CancelReasonCopy.back, systemImage: "chevron.left")
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.primary)
                    .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityHint("回到上一步，不取消")
            .accessibilityIdentifier("cancelReasonBack")

            Text(CancelReasonCopy.title)
                .font(AppFonts.title())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)

            Text(CancelReasonCopy.explanation(counterpart: counterpart))
                .font(AppFonts.body())
                .foregroundColor(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                ForEach(Array(reasons.enumerated()), id: \.element) { index, reason in
                    if index > 0 { Divider() }
                    reasonRow(reason)
                }
            }
            .background(AppColors.Flow.page)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button { onCancel(nil) } label: {
                Group {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text(CancelReasonCopy.skip)
                            .font(AppFonts.body())
                            .foregroundColor(AppColors.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityLabel(CancelReasonCopy.skip)
            .accessibilityIdentifier("cancelReasonSkip")
        }
        .onAppear { titleFocused = true }
    }

    private func reasonRow(_ reason: OrderCancelReason) -> some View {
        Button { onCancel(reason) } label: {
            Text(reason.displayName)
                .font(AppFonts.body().weight(.semibold))
                .foregroundColor(AppColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .leading)
                .padding(.horizontal, 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSubmitting)
        .accessibilityLabel(reason.displayName)
        .accessibilityHint(CancelReasonCopy.rowHint(counterpart: counterpart))
        .accessibilityIdentifier("cancelReason_\(reason.rawValue)")
    }
}
