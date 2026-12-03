import ActivityKit
import Foundation

// 约跑进度卡接后端推送（backend#950，契约在后端 `docs/live-activity.md`）。拆出来只为 SwiftLint 的类型长度上限。

@available(iOS 16.2, *)
extension BlindOrderActivityController {
    /// 上传 push token。由 `AppState` 装配时注入（同 `GuideRunActivityController.tokenUploader`）。
    var tokenUploader: LiveActivityUpdateTokenReporter.Upload? {
        get { tokens.upload }
        set { tokens.upload = newValue }
    }

    /// App 启动时调一次：盯住已在锁屏上的卡和之后新起的卡（含后端远程起的），拿到 token 就传。
    func startWatchingSystem() {
        guard !Self.isRunningUnderTests else { return }
        watcher.watchSystem()
    }

    /// 屏幕上已有的卡（后端远程起的、App 被杀前起的）：盯它的 token，收掉同一单的重复卡。
    func adoptForPush(_ live: Activity<BlindOrderActivityAttributes>) {
        watcher.watch(live)
        endDuplicates(of: live)
    }

    /// 后端在推这张卡、而本地要把它往回改 ⇒ 不改，交给推送（`LiveActivityLocalUpdatePolicy`）。
    func isBehindPush(
        _ live: Activity<BlindOrderActivityAttributes>,
        previous: BlindOrderActivityAttributes.ContentState?,
        proposed: BlindOrderActivityAttributes.ContentState
    ) -> Bool {
        !LiveActivityLocalUpdatePolicy.allows(
            currentRank: previous?.phase.flowRank,
            proposedRank: proposed.phase.flowRank,
            pushDriven: tokens.isPushDriven(activityID: live.id)
        )
    }

    func forgetToken(of activity: Activity<BlindOrderActivityAttributes>) {
        watcher.stop(activityID: activity.id)
        tokens.forget(activityID: activity.id)
    }

    /// 本地更新后补传一次：卡到了后端收 token 的那一屏、或上次没传成。
    func retryTokenUpload(of activity: Activity<BlindOrderActivityAttributes>, phase: BlindOrderActivityPhase) {
        let id = activity.id
        Task { await tokens.retry(activityID: id, acceptsNow: phase.acceptsPushToken) }
    }

    /// 同一单有两张（开跑前 30 分钟 App 本地起的那一刻后端也远程起了）：留一张，其余收掉，
    /// 并把留下那张的 token 再传一次（后端存的可能是被收掉那张的）。
    private func endDuplicates(of kept: Activity<BlindOrderActivityAttributes>) {
        let extras = Activity<BlindOrderActivityAttributes>.activities.filter {
            $0.id != kept.id && $0.attributes.orderID == kept.attributes.orderID
                && $0.activityState != .ended && $0.activityState != .dismissed
        }
        guard !extras.isEmpty else { return }
        for activity in extras { forgetToken(of: activity) }
        tokens.markNeedsResend(activityID: kept.id)
        Task { for activity in extras { await activity.end(nil, dismissalPolicy: .immediate) } }
        NSLog("[AidRun] 约跑进度卡同一单有 %d 张重复，已收掉", extras.count)
    }

    /// 先要推送 token；系统拒绝（例如没有推送能力的个人开发团队）就退回纯本地卡，**卡照样起**。
    static func requestWithPushToken(
        attributes: BlindOrderActivityAttributes,
        content: ActivityContent<BlindOrderActivityAttributes.ContentState>
    ) throws -> Activity<BlindOrderActivityAttributes> {
        do {
            return try Activity.request(attributes: attributes, content: content, pushType: .token)
        } catch {
            NSLog("[AidRun] 约跑进度锁屏卡拿不到推送 token，改为本地更新：%@", String(describing: error))
            return try Activity.request(attributes: attributes, content: content, pushType: nil)
        }
    }
}

// 只有 app 侧用，不放进与 widget 共用的 `BlindOrderActivityShared.swift`。
extension BlindOrderActivityPhase {
    /// 后端 `/api/devices/blind-live-activity-token` 收 token 的屏（backend#950）：收卡那几屏以外都收。
    var acceptsPushToken: Bool { !endsCard }

    /// 流程里的先后，用法同 `GuideRunAttributes.Phase.flowRank`：后端已收下这张卡的 token 时，
    /// 本地更新不许往回改（重新匹配这类真的往回走，后端会推）。取消 / 没找到不比。
    var flowRank: Int? {
        switch self {
        case .matching: return 0
        case .talking: return 1
        case .confirmPlan: return 2
        case .scheduled: return 3
        case .preRun: return 4
        case .enRoute: return 5
        case .arrived: return 6
        case .cancelled, .noVolunteer: return nil
        }
    }
}
