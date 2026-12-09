import SwiftUI
import UIKit

// MARK: - 跑步中 / 跑完了：整屏一种底色（两端共用，2026-12-01）
//
// 定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`（负责人 2026-12-01 选方向 A、中间键长按结束、跟随系统明暗）。
// 取代 v8 的「浅灰底 + 彩色卡 + 白卡」：数字直接压在页底上，卡片退成分隔线分开的行，
// 陪跑员端底部是三个圆键。行为、文案、读屏念法都不变。
//
// 同日装机后改（DECISION.md「装机看过之后的修改」）：颜色全部取 App 已有的值，不再有这一页专用的灰青色；
// 数字降一档、字重降到粗体；三个数字照「跑步记录」上色（里程靛蓝、用时琥珀、配速青）。

/// 这一页用到的颜色。每一项都是 App 已有的取值（出处写在行尾），这里只是集中起来。
/// 对比度由 `RunScreenColorContrastTests` 亮暗各算一次。
enum RunScreenPalette {
    typealias Tone = AppColors.Tone

    /// 页底，两屏一样（`Flow.pageTone`，同订单页）。
    static let pageTone = AppColors.Flow.pageTone
    static let primaryTextTone = AppColors.Flow.primaryTextTone
    static let labelTone = AppColors.Flow.secondaryTextTone
    /// 三个数字的颜色，同跑步记录（`RunRecordMetric`）。颜色只是冗余线索，每个数字下面都有灰色标签。
    static let distanceTone = AppColors.RunRecordMetric.distanceIndigoTone
    static let durationTone = AppColors.RunRecordMetric.timeAmberTone
    static let paceTone = AppColors.RunRecordMetric.paceTealTone
    /// 进度条与长按进度圈。跑步中青（`VolunteerHome.durationTeal`），跑完了绿（`success`）。
    static let runningAccentTone = AppColors.VolunteerHome.durationTealTone
    static let finishedAccentTone = Tone(light: 0x1B7F3B, dark: 0x30D158)
    /// 两侧圆键与次按钮：同 App 的次按钮（浅蓝底 + 同色细描边 + 蓝图标）。底压页面只有约 1.2:1，边界靠描边。
    static let keyFillTone = AppColors.ButtonPalette.secondaryFillTone
    static let keyInkTone = AppColors.ButtonPalette.secondaryInkTone
    /// 圆键亮起（播报已开、正在响）：实心蓝底白图标，同 App 主按钮的蓝（`ButtonPalette.primaryFillTone`）。
    static let keyOnTone = AppColors.ButtonPalette.primaryFillTone
    /// 中间大键（长按结束、继续），上面是白色图标。亮色是订单流程主按钮的藏青（`Flow.navyTone`）；
    /// 暗色藏青压黑底只有 1.80:1，整个键会化进页底，换一档暗色蓝。不直接用 `ButtonPalette.primaryFillTone`（压黑 4.36）：
    /// 真机审计比的是面积最大的两种颜色（黑页底与这枚圆），4.36 不到 4.5 报 Contrast（#1079 / #959，12-06）。
    /// `#0A73E6` 压黑 4.61、白图标 4.56，两头都过 4.5；亮色不变。
    static let mainKeyTone = Tone(light: AppColors.Flow.navyTone.light, dark: 0x0A73E6)
    /// 进度条的槽（`ButtonPalette.neutralFillTone`）。纯装饰：进度另有一行字。
    static let trackTone = AppColors.ButtonPalette.neutralFillTone

    private static func dynamic(_ tone: Tone) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: tone.dark) : UIColor(rgb: tone.light) })
    }

    static let page = dynamic(pageTone)
    static let primaryText = dynamic(primaryTextTone)
    static let label = dynamic(labelTone)
    static let distance = dynamic(distanceTone)
    static let duration = dynamic(durationTone)
    static let pace = dynamic(paceTone)
    static func accent(isFinished: Bool) -> Color { dynamic(isFinished ? finishedAccentTone : runningAccentTone) }
    static let keyFill = dynamic(keyFillTone)
    static let keyInk = dynamic(keyInkTone)
    static let keyOn = dynamic(keyOnTone)
    static let mainKey = dynamic(mainKeyTone)
    static let track = dynamic(trackTone)
    static let hairline = AppColors.Flow.separator
}

enum RunScreenMetrics {
    /// 粗体，同首页的数字。里程两屏同一个字号，所以落在同一个位置。
    /// 装机后两轮：120pt 最粗嫌挤 → 88pt 居中嫌上下空白大（各约 130 / 170pt）→ 96pt，用时配速竖排撑满中间。
    static let distanceFont: (CGFloat, Font.Weight, Font.TextStyle) = (96, .bold, .largeTitle)
    static let distanceUnitFont: (CGFloat, Font.Weight, Font.TextStyle) = (22, .semibold, .title2)
    /// 跑步中用时、配速各占一行；跑完了两格并排、小一档。
    static let runningMetricFont: (CGFloat, Font.Weight, Font.TextStyle) = (56, .bold, .largeTitle)
    static let finishedMetricFont: (CGFloat, Font.Weight, Font.TextStyle) = (44, .bold, .title)
    static let labelFont: (CGFloat, Font.Weight, Font.TextStyle) = (15, .regular, .subheadline)
    /// 地图页抽屉收起时的小号一行（`BlindRunHeroCard.isCompact`）。11-09 的 V6 是 44 / 22pt，2026-12-10 定稿放大一档。
    static let compactDistanceFont: (CGFloat, Font.Weight, Font.TextStyle) = (52, .bold, .largeTitle)
    static let compactUnitFont: (CGFloat, Font.Weight, Font.TextStyle) = (17, .semibold, .headline)
    static let compactMetricFont: (CGFloat, Font.Weight, Font.TextStyle) = (26, .bold, .title2)
    static let compactLabelFont: (CGFloat, Font.Weight, Font.TextStyle) = (13, .regular, .footnote)
    static let planBarHeight: CGFloat = 6
    static let keyDiameter: CGFloat = 68
    static let mainKeyDiameter: CGFloat = 88
    static let keyStrokeWidth: CGFloat = 1.5
    /// 中间大键外面那一圈（长按进度在这一圈上走）。
    static let mainKeyRingWidth: CGFloat = 4
    static let mainKeyRingGap: CGFloat = 3
}

private struct RunScreenFlatKey: EnvironmentKey {
    static let defaultValue = false
}

private struct RunScreenFinishedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// `RunCardsScaffold` 里为真：`BlindRunCardSurface` 不画白卡，只在上沿画一条分隔线。
    var runScreenFlat: Bool {
        get { self[RunScreenFlatKey.self] }
        set { self[RunScreenFlatKey.self] = newValue }
    }

    /// 这一屏是「跑完了」：强调色用绿。
    var runScreenFinished: Bool {
        get { self[RunScreenFinishedKey.self] }
        set { self[RunScreenFinishedKey.self] = newValue }
    }
}

// MARK: - 圆键

/// 圆键的样子：圆 + 下面一行小字。只管画，按不按得动、读屏怎么念由调用方挂。
/// `isOn`：亮起（播报已开、正在响）。
struct RunRoundKeyLabel: View {
    let systemImage: String
    let caption: String
    var isOn = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .semibold))
                .foregroundColor(isOn ? .white : RunScreenPalette.keyInk)
                .frame(width: RunScreenMetrics.keyDiameter, height: RunScreenMetrics.keyDiameter)
                .background(Circle().fill(isOn ? RunScreenPalette.keyOn : RunScreenPalette.keyFill))
                .overlay {
                    if !isOn {
                        Circle().strokeBorder(RunScreenPalette.keyInk, lineWidth: RunScreenMetrics.keyStrokeWidth)
                    }
                }
            RunKeyCaption(text: caption)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// 圆键下面那行小字，三个键同一个样子（主文字色，好认是哪个键）。
/// 辅助功能字号下照样显示（#790）：之前 AX 档整行藏掉，低视力陪跑员只看得到三个图标，分不清哪个是结束。
/// 字变大后底栏会变高，上面的数字区本来就能滚动（`RunCardsScaffold`），挤不出屏幕。
struct RunKeyCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .flowFont((15, .medium, .footnote), monospacedDigit: true)
            .foregroundColor(RunScreenPalette.primaryText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}
