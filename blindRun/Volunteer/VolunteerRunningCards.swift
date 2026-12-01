import SwiftUI

// 陪跑员跑步中页（`VolunteerRunningPage`）底部的两个圆键：耳机语音播报、让跑者手机响。
// 2026-12-01 起从数字下面的两张白卡挪到底部，和中间的「长按结束」排成一排
// （定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`）。动作、文案、读屏念法不变。

/// 「耳机语音播报」开关，画成圆键：开着时亮起，下面小字写「播报 · 已开 / 未开」。
/// 读屏拿到的仍是一个系统开关（`accessibilityRepresentation`）：念「耳机语音播报，每 1 公里播报一次里程和用时，开关按钮，开 / 关」，
/// 与改前的 `Toggle` 一样。iOS 16 没有 `.isToggle`，只挂 `.isButton` 会让它听起来是个普通按钮。
struct VolunteerRunVoiceToggle: View {
    @AppStorage(VolunteerRunVoiceBroadcast.defaultsKey) private var isOn = false

    static func caption(isOn: Bool) -> String { isOn ? "播报 · 已开" : "播报 · 未开" }

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            RunRoundKeyLabel(
                systemImage: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill",
                caption: Self.caption(isOn: isOn),
                isOn: isOn
            )
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) {
                Text(VolunteerRunCopy.voiceToggleTitle)
                Text(VolunteerRunCopy.voiceToggleSubtitle)
            }
        }
        .accessibilityIdentifier("volunteerRunVoiceToggle")
    }
}

/// 「让李*的手机响起来」圆键。动作与跑步中求助面板那一行相同（`ringRunner`，后端 #445），
/// 走散时不用先开面板。响铃中亮起且不可点、登录过期时不可点（同面板那一行）；结果走页面的结果面。
struct VolunteerRunRingCard: View {
    /// 读屏念的称呼（不带掩码星号）。
    let runnerNameSpoken: String
    let isRinging: Bool
    /// 登录没过期。过期时这枚键变淡。
    var isRingEnabled = true
    let isEnabled: Bool
    let onRing: () -> Void

    /// 圆键下面那行小字（定稿 V1）。地方只有约 100pt 宽，不带名字；读屏仍念带名字的整句。
    static let keyCaption = "让跑者手机响"

    /// 这枚键可不可点：登录没过期、且不在响铃中（后端 `ringingUntil` 之前）。用例 `VolunteerRunFinishedSummaryTests`。
    static func isTappable(isRingEnabled: Bool, isRinging: Bool) -> Bool {
        isRingEnabled && !isRinging
    }

    var body: some View {
        Button(action: onRing) {
            RunRoundKeyLabel(
                systemImage: "bell.fill",
                caption: isRinging ? VolunteerRunCopy.ringingRowTitle : Self.keyCaption,
                isOn: isRinging
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        // 响铃中是「亮着但按不动」，不变淡；登录过期才变淡。
        .opacity(isEnabled || (isRinging && isRingEnabled) ? 1 : 0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(isRinging ? VolunteerRunCopy.ringingRowTitle : VolunteerRunCopy.ringRowTitle(runnerNameSpoken))
        .accessibilityHint(VolunteerRunCopy.ringRowSubtitle)
        .accessibilityIdentifier("volunteerRunRingButton")
    }
}
