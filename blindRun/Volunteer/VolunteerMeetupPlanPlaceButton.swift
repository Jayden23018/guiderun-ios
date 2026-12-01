import SwiftUI

// MARK: - 新集合点核实不了（backend#1092）
//
// 改了集合点时，后端按新坐标用高德逆地理算地址，陪跑员选的地点名称不作数。算不出 → 503
// `INTRO_CALL_PLAN_LOCATION_UNVERIFIED`。不带集合点三项重新提交照常成功。
// 被拒的这一次也计入每轮提交次数（契约），所以客户端不自动重试，由陪跑员自己点。

extension IntroCallMeetupCopy {
    /// 契约错误码表里的提示原话，加句号与本文件其余提示一致。
    static let planLocationUnverified = "暂时核实不了新地点，可以先不改地点提交。"
}

extension VolunteerMeetupPlanCopy {
    static let submitWithoutPlaceButton = "不改地点，直接提交"
    static let submitWithoutPlaceHint = "集合地点按原约定，其他已填的内容一起提交"
}

extension VolunteerMeetupPlanDraft {
    /// 集合地点以外挡住提交的那一条本地校验（与表单 `canSubmit` 同口径，只是不看地点）。nil = 过得去。
    func blockerIgnoringPlace(now: Date, windowEndsAt: Date?, maxLeadDays: Int) -> String? {
        if let timeError = timeError(now: now, windowEndsAt: windowEndsAt, maxLeadDays: maxLeadDays) { return timeError }
        if isMeetSpotNoteTooLong { return VolunteerMeetupPlanCopy.meetSpotTooLong }
        return isSpecialNotesTooLong ? VolunteerMeetupPlanCopy.notesTooLong : nil
    }

    /// 503 之后点「不改地点，直接提交」：本地校验过得去才去掉集合点三项并给出请求体，其余已填的照交。
    /// 过不去返回 nil、草稿不动 —— 按钮此时本来就置灰，原因写在按钮下面和读屏提示里（不会清了地点却什么都没发生）。
    mutating func submitWithoutPlace(now: Date, windowEndsAt: Date?, maxLeadDays: Int) -> IntroCallPlanRequest? {
        guard blockerIgnoringPlace(now: now, windowEndsAt: windowEndsAt, maxLeadDays: maxLeadDays) == nil else { return nil }
        place = nil
        return request()
    }
}

/// 集合地点那一块下面的按钮：平时是「恢复原定地点」；收到 503 之后换成「不改地点，直接提交」。
/// 两者都把集合点恢复成原约，后者接着提交。放在原来那枚的位置，错误提示就在它正上方。
struct VolunteerMeetupPlanPlaceButton: View {
    let offersSubmitWithoutPlace: Bool
    let isSubmitting: Bool
    /// 别处的本地校验挡着时那一句（`blockerIgnoringPlace`）：「不改地点，直接提交」置灰，并说清先改哪一项。
    let blocker: String?
    let action: () -> Void

    var body: some View {
        if offersSubmitWithoutPlace {
            FlowActionButton(
                VolunteerMeetupPlanCopy.submitWithoutPlaceButton,
                style: .outlined,
                isLoading: isSubmitting,
                isEnabled: !isSubmitting && blocker == nil,
                accessibilityHint: blocker.map { "先改好这一项：\($0)" } ?? VolunteerMeetupPlanCopy.submitWithoutPlaceHint,
                action: action
            )
            .accessibilityIdentifier("volunteerMeetupPlanSubmitWithoutPlaceButton")
            if let blocker {
                // 读屏在按钮的提示里已经念了，这里只给看屏幕的人。
                Text("先改好这一项：\(blocker)")
                    .flowFont(FlowV2Fonts.subhead())
                    .foregroundColor(AppColors.Flow.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        } else {
            FlowTextButton(title: VolunteerMeetupPlanCopy.restorePlaceButton, tone: .link, action: action)
        }
    }
}
