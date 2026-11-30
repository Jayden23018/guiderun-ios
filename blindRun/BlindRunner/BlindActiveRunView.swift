import SwiftUI

// 跑步中那三个数字的视图 `BlindActiveRunView` 原在这里，只给改版前的四步骨架用；
// 骨架 2026-11-30 删除（#948）后它没有调用点，一并删除。现在的三个数字在 `BlindRunHeroCard`（订单页 v8）。

// MARK: - 求助的结果面

/// 求助发出之后屏幕上该出现的东西：进行时 / 失败文案、失败后的拨号兜底、撤销本次求助。
///
/// 🔴 **三块都不是装饰。** 云端求助最坏路径是等定位 5 秒 + 请求超时 15 秒，按下到听见
/// 「未发出」最长 20 秒；那之后如果屏幕上没有任何**能按的东西**，用户就只剩一句 TTS ——
/// 而不开读屏的低视力用户屏幕上零变化（记忆 `claimed-fallback-may-not-exist-in-release`）。
/// 撤销权同理：`AGENTS.md` §6 规定撤销只在受助者本人和客服手里，盲人端不能没有这个入口。
///
/// 🚩 **必须自己 `@ObservedObject` 持有 coordinator。** `AppState.emergencyCoordinator`
/// 是 `let` 不是 `@Published`，从 `AppState` 上读 `.state` 读得到但**不会触发重绘** ——
/// 症状是求助失败之后这一块半天不出现，直到下一次 5 秒轮询碰巧刷新了整页
/// （记忆 `nested-observableobject-does-not-republish`）。
struct BlindRunSafetyResultSection: View {
    @ObservedObject var coordinator: EmergencyCoordinator
    /// 云端求助失败后的一跳拨号兜底。**不能让用户再走一遍「求助 → 菜单 → 拨号」。**
    let onLocalCall: () -> Void
    /// 本人撤销自己刚发出的求助（`PUT /api/emergency/{id}/cancel`）。
    let onCancelOwnEmergency: () -> Void

    var body: some View {
        // 三块同时为空时整个 `VStack` 不占高度，所以不需要外面再包一层条件 ——
        // 正常状态下这一段在屏幕上什么都不是。
        VStack(spacing: 10) {
            if let message = coordinator.statusMessage {
                EmergencyStatusNotice(message: message, isFailure: coordinator.state.isFailure)
            }

            // 判据直接读 `state.isFailure`，新增失败态自动进来。
            if coordinator.state.isFailure {
                FlowActionButton(
                    EmergencySafetyCopy.homeCallTitle,
                    style: .ghost,
                    accessibilityHint: EmergencySafetyCopy.cloudFailedCallAccessibilityHint,
                    action: onLocalCall
                )
                .accessibilityIdentifier("blindActiveRunFailureCallButton")
            }

            // 只有本人发出、且还没结束的求助才谈得上撤销。
            if coordinator.activeEvent != nil {
                FlowActionButton(
                    EmergencySafetyCopy.cancelButtonTitleForOwner,
                    style: .ghost,
                    accessibilityHint: "误触时撤销本次求助，需要确认",
                    action: onCancelOwnEmergency
                )
                .accessibilityIdentifier("blindActiveRunCancelEmergencyButton")
            }
        }
    }
}

// MARK: - 预览与单测共用的数字

#if DEBUG
extension TrackStats {
    /// 预览与单测共用的一组数字（设计稿 ③ 那一屏的取值：3.20 公里 / 21:04 / 6'30"）。
    static let previewRunning = TrackStats(
        distanceMeters: 3_204,
        durationSeconds: 1_264,
        avgPaceSecPerKm: 390
    )

    /// 设计稿 ④ 那一屏的取值：5.20 公里 / 33:41 / 6'28"。
    static let previewFinished = TrackStats(
        distanceMeters: 5_204,
        durationSeconds: 2_021,
        avgPaceSecPerKm: 388
    )
}
#endif
