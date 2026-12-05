import Foundation

extension VolunteerRegistrationViewModel {
    /// 活体结果轮询报错时要显示的文案；409 `ID_CARD_ALREADY_REGISTERED` 顺带放掉这次活体（后端 #1098）。
    ///
    /// 后端允许一条例外路径（占号的那个账号注销后再轮询即可通过），但负责人定的主路径是「用原账号登录」。
    /// 所以这里仍放掉 certifyId，不留「查询活体认证结果」按钮反复撞 409；走例外路径的人重新刷脸即可。
    /// 放在扩展里是因为 `VolunteerRegistrationFlowView.swift` 受 SwiftLint 行数棘轮约束，只许变短。
    func faceVerifyResultErrorMessage(after error: APIError) -> String {
        if error.errorCode == .idCardAlreadyRegistered {
            activeCertifyId = nil
            faceVerifyMessage = nil
        }
        return error.localizedMessage
    }
}
