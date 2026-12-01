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

/// 集合地点那一块下面的按钮：平时是「恢复原定地点」；收到 503 之后换成「不改地点，直接提交」。
/// 两者都把集合点恢复成原约，后者接着提交。放在原来那枚的位置，错误提示就在它正上方。
struct VolunteerMeetupPlanPlaceButton: View {
    let offersSubmitWithoutPlace: Bool
    let isSubmitting: Bool
    let action: () -> Void

    var body: some View {
        if offersSubmitWithoutPlace {
            FlowActionButton(
                VolunteerMeetupPlanCopy.submitWithoutPlaceButton,
                style: .outlined,
                isLoading: isSubmitting,
                isEnabled: !isSubmitting,
                accessibilityHint: VolunteerMeetupPlanCopy.submitWithoutPlaceHint,
                action: action
            )
            .accessibilityIdentifier("volunteerMeetupPlanSubmitWithoutPlaceButton")
        } else {
            FlowTextButton(title: VolunteerMeetupPlanCopy.restorePlaceButton, tone: .link, action: action)
        }
    }
}
