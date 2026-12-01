import SwiftUI
import UIKit

// MARK: - 跑步中 / 跑完了：整屏一种底色（两端共用，2026-12-01）
//
// 定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`（负责人 2026-12-01 选方向 A、中间键长按结束、跟随系统明暗）。
// 取代 v8 的「浅灰底 + 彩色卡 + 白卡」：数字直接压在页底上，卡片退成分隔线分开的行，
// 陪跑员端底部是三个圆键。行为、文案、读屏念法都不变。

/// 这一页自己的颜色。亮暗各一套，跟随系统。取值成对放在 `*Tone` 里，对比度由 `RunScreenColorContrastTests` 亮暗各算一次。
enum RunScreenPalette {
    typealias Tone = (light: UInt32, dark: UInt32)

    /// 页底。暗色下跑步中偏青、跑完了偏绿，亮色两屏同一个浅灰。
    static let runningPageTone: Tone = (0xF2F4F5, 0x061517)
    static let finishedPageTone: Tone = (0xF2F4F5, 0x06170E)
    static let primaryTextTone: Tone = (0x0B1F21, 0xFFFFFF)
    static let labelTone: Tone = (0x3F5F63, 0x9FC9CC)
    /// 进度条、连绳、亮起的圆键。跑步中青（同 `VolunteerHome.durationTeal`），跑完了绿。
    static let runningAccentTone: Tone = (0x0A6B72, 0x4FC3CC)
    static let finishedAccentTone: Tone = (0x1B6E3F, 0x5BE08A)
    /// 压在强调色上的字与图标。
    static let onAccentTone: Tone = (0xFFFFFF, 0x04282B)
    static let keyFillTone: Tone = (0xDCE7E8, 0x17363A)
    /// 圆键与次按钮的描边：底色与页底只差 1.1–1.4，边界靠这一圈。
    static let keyStrokeTone: Tone = (0x6E8A8D, 0x4A8388)
    static let hairlineTone: Tone = (0xC9D3D5, 0x1B3A3E)

    private static func dynamic(_ tone: Tone) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: tone.dark) : UIColor(rgb: tone.light) })
    }

    static func page(isFinished: Bool) -> Color { dynamic(isFinished ? finishedPageTone : runningPageTone) }
    static let primaryText = dynamic(primaryTextTone)
    static let label = dynamic(labelTone)
    static func accent(isFinished: Bool) -> Color { dynamic(isFinished ? finishedAccentTone : runningAccentTone) }
    static let onAccent = dynamic(onAccentTone)
    static let keyFill = dynamic(keyFillTone)
    static let keyStroke = dynamic(keyStrokeTone)
    /// 进度条的槽，与圆键底同色。
    static let track = dynamic(keyFillTone)
    static let hairline = dynamic(hairlineTone)
}

enum RunScreenMetrics {
    static let distanceFont: (CGFloat, Font.Weight, Font.TextStyle) = (120, .heavy, .largeTitle)
    static let distanceUnitFont: (CGFloat, Font.Weight, Font.TextStyle) = (26, .bold, .title2)
    /// 跑步中用时、配速各占一行；跑完了两格并排、小一档。
    static let runningMetricFont: (CGFloat, Font.Weight, Font.TextStyle) = (64, .heavy, .largeTitle)
    static let finishedMetricFont: (CGFloat, Font.Weight, Font.TextStyle) = (44, .heavy, .title)
    static let labelFont: (CGFloat, Font.Weight, Font.TextStyle) = (15, .semibold, .subheadline)
    static let planBarHeight: CGFloat = 6
    static let avatarDiameter: CGFloat = 40
    static let keyDiameter: CGFloat = 68
    static let mainKeyDiameter: CGFloat = 96
    static let keyStrokeWidth: CGFloat = 1.5
    static let mainKeyRingWidth: CGFloat = 5

    /// 圆键下面那行小字在辅助功能字号下不显示：一列只有约 100pt 宽，放大后每行两个字、一排键会占掉半屏，
    /// 而这一排在不能滚动的底栏里，会把数字挤出屏幕。图标和读屏标签照常在。
    static func showsKeyCaption(_ size: DynamicTypeSize) -> Bool { !size.isAccessibilitySize }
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

// MARK: - 「我 ～ 对方」连绳

/// 两个圆头像中间一小段绳。纯装饰，对读屏隐藏（念法由标题那一行承担）。
/// `isLinked == false`（收不到对方位置、已暂停）时绳子和对方头像退成灰。
struct RunTetherMark: View {
    let partnerInitial: String
    var isLinked = true
    @Environment(\.runScreenFinished) private var isFinished

    var body: some View {
        let accent = RunScreenPalette.accent(isFinished: isFinished)
        HStack(spacing: 4) {
            avatar("我", fill: RunScreenPalette.keyFill, ink: RunScreenPalette.primaryText)
            RunRopeShape()
                .stroke(isLinked ? accent : RunScreenPalette.keyStroke, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .frame(width: 22, height: 10)
            avatar(
                partnerInitial,
                fill: isLinked ? accent : RunScreenPalette.keyFill,
                ink: isLinked ? RunScreenPalette.onAccent : RunScreenPalette.primaryText
            )
        }
        .accessibilityHidden(true)
    }

    private func avatar(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .bold))
            .foregroundColor(ink)
            .frame(width: RunScreenMetrics.avatarDiameter, height: RunScreenMetrics.avatarDiameter)
            .background(Circle().fill(fill))
    }
}

/// 一段两个起伏的波浪线。
private struct RunRopeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let mid = rect.midY
        let step = rect.width / 4
        path.move(to: CGPoint(x: rect.minX, y: mid))
        for index in 0..<4 {
            let x = rect.minX + step * CGFloat(index)
            let peak = index.isMultiple(of: 2) ? rect.minY : rect.maxY
            path.addQuadCurve(to: CGPoint(x: x + step, y: mid), control: CGPoint(x: x + step / 2, y: peak))
        }
        return path
    }
}

// MARK: - 圆键

/// 圆键的样子：圆 + 下面一行小字。只管画，按不按得动、读屏怎么念由调用方挂。
/// `isOn`：亮起（播报已开、正在响）。
struct RunRoundKeyLabel: View {
    let systemImage: String
    let caption: String
    var isOn = false
    @Environment(\.runScreenFinished) private var isFinished
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .semibold))
                .foregroundColor(isOn ? RunScreenPalette.onAccent : RunScreenPalette.primaryText)
                .frame(width: RunScreenMetrics.keyDiameter, height: RunScreenMetrics.keyDiameter)
                .background(Circle().fill(isOn ? RunScreenPalette.accent(isFinished: isFinished) : RunScreenPalette.keyFill))
                .overlay {
                    if !isOn {
                        Circle().strokeBorder(RunScreenPalette.keyStroke, lineWidth: RunScreenMetrics.keyStrokeWidth)
                    }
                }
            if RunScreenMetrics.showsKeyCaption(dynamicTypeSize) {
                Text(caption)
                    .flowFont((14, .semibold, .footnote), monospacedDigit: true)
                    .foregroundColor(RunScreenPalette.label)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}
