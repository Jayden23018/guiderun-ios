import SwiftUI

// 邀请卡的三格数据。从 `VolunteerInviteSheet.swift` 搬出（那个文件只许变短，SwiftLint 棘轮 #488），
// 常规字号下的样子与搬出前相同；辅助功能字号的竖排是 #790 加的。

extension VolunteerInviteCard {
    /// 三格数据（§4.4.2 第 6 项）。**缺哪格就不画哪格**，不摆「--」——
    /// 用户没填时后端整个键不出现，写「未填写」是把「不知道」显示成一个值。
    ///
    /// 🔴 **不画竖分隔线，底色是页面灰不是浅蓝**（`.m3{background:var(--ui-bg)}`）。
    /// 竖线把一块柔和的底切成了表格，而这三格不是表格，是三个并排的数。
    ///
    /// 辅助功能字号下改成上下排、每格左对齐（#790）：三格并排时 AX5 下每格不到一指宽，
    /// 配速那格折成 7 行，把「接下这次陪跑」推出屏幕。读屏念法不变。
    @ViewBuilder
    func metrics(stacked: Bool) -> some View {
        let tiles: [InviteMetricTile] = [
            invite.order.distanceToStartKm.map {
                InviteMetricTile(
                    label: VolunteerInviteCopy.distanceToStartLabel,
                    value: RunPlanFormat.kilometresValue($0),
                    unit: "公里"
                )
            },
            RunPlanFormat.plannedDistanceParts(meters: invite.order.plannedDistanceMeters).map {
                InviteMetricTile(
                    label: VolunteerOrderFlowCopy.plannedDistanceLabel,
                    value: $0.value,
                    unit: $0.unit
                )
            },
            invite.order.plannedPaceText.map {
                InviteMetricTile(label: VolunteerOrderFlowCopy.paceLabel, value: $0, unit: nil)
            }
        ].compactMap { $0 }

        if !tiles.isEmpty {
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(tiles) { metricTile($0, alignment: .leading) }
                    }
                } else {
                    HStack(spacing: 0) {
                        ForEach(tiles) { metricTile($0, alignment: .center) }
                    }
                }
            }
            .padding(.vertical, FlowMetrics.inviteMetricTileVerticalPadding)
            .padding(.horizontal, FlowMetrics.inviteMetricTileHorizontalPadding)
            .frame(maxWidth: .infinity)
            .background(AppColors.Flow.page)
            .clipShape(
                RoundedRectangle(cornerRadius: FlowMetrics.inviteMetricTileRadius, style: .continuous)
            )
        }
    }

    private func metricTile(_ tile: InviteMetricTile, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(tile.value)
                    .flowFont(FlowFonts.inviteMetricValue())
                    .foregroundColor(AppColors.Flow.primaryText)
                if let unit = tile.unit {
                    Text(unit)
                        .flowFont(FlowFonts.inviteMetricUnit())
                        .foregroundColor(AppColors.Flow.primaryText)
                }
            }
            .multilineTextAlignment(alignment == .leading ? .leading : .center)

            Text(tile.label)
                .flowFont(FlowFonts.inviteMetricLabel())
                .foregroundColor(AppColors.Flow.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
        .accessibilityElement(children: .ignore)
        // 读屏念「离你，3.2 公里」而不是屏幕上的「3.2 公里 / 离你」——
        // 屏幕上值在上是为了扫读，念出来必须先说这是什么。
        .accessibilityLabel(tile.spokenLabel)
    }
}

/// 三格里的一格。值与单位分开存，是因为它们在稿子里是两个字号（`.m3 b` / `.m3 b small`）。
struct InviteMetricTile: Identifiable {
    let label: String
    let value: String
    let unit: String?

    var id: String { label }
    var spokenLabel: String { "\(label)，\(value)\(unit.map { " \($0)" } ?? "")" }
}

extension VolunteerInviteCard {
    /// 同一张卡画哪一部分。辅助功能字号下待回复那一形态拆成两半（#790）：
    /// 时间、地点、三格、跑者在滚动区里，「接下这次陪跑 / 这次去不了 / 查看详情」钉在卡底，
    /// 2 分钟倒计时内不用先滑过整张卡才找得到接单。读屏顺序不变（内容在前、按钮在后）。
    enum Part {
        case all, content, actions
    }
}
