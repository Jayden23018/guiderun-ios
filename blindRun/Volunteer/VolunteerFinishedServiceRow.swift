import SwiftUI

/// 跑完了抽屉里的「志愿时长　45 分钟」一行（`docs/ui/mockups/run-map-drawer-20261210/`）。
/// 整屏版的行：透明底、上沿一条分隔线（同 `VolunteerCompletionStarProgress`），不套卡。
struct VolunteerFinishedServiceRow: View {
    let minutes: Int64

    var body: some View {
        let value = RunRecordHistoryViewModel.serviceDuration(minutes)
        HStack {
            Text("志愿时长")
                .flowFont(FlowV2Fonts.callout())
                .foregroundColor(RunScreenPalette.label)
            Spacer(minLength: 8)
            Text(value)
                .flowFont(FlowV2Fonts.callout(), monospacedDigit: true)
                .foregroundColor(RunScreenPalette.primaryText)
        }
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(RunScreenPalette.hairline)
                .frame(height: 1)
                .padding(.horizontal, 8)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("志愿时长，\(value)")
        .accessibilityIdentifier("volunteerRunFinishedServiceRow")
    }
}
