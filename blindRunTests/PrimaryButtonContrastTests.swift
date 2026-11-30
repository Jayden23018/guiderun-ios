import SwiftUI
import UIKit
import XCTest
@testable import blindRun

/// 实心主按钮的底色与字色（#527）。
///
/// 起因：`AccentColor` 资源没定义颜色、全仓又没有根 `.tint`，`.borderedProminent` 的白字压在系统蓝上
/// （亮 4.02:1、暗 3.65:1）；标签页容器里 tint 是 `Flow.tabSelected`，暗色档纯白 ⇒ 白底白字。
/// 修法是 `AccentColor` 取 `primary` 同值，实心按钮一律走 `PrimaryButtonStyle`（底色与字色成对给出）。
final class PrimaryButtonContrastTests: XCTestCase {

    private static let bodyText = 4.5
    /// WCAG 1.4.3 的「大字」（≥14pt 粗体）门槛。`PrimaryButtonStyle` 的字是 `title3.bold`（20pt 粗体）。
    private static let largeText = 3.0

    func testAccentColorAssetIsThePrimaryTone() throws {
        let primary = try Self.primaryTone()
        let accent = try XCTUnwrap(
            UIColor(named: "AccentColor", in: Bundle(for: AppState.self), compatibleWith: nil),
            "AccentColor 资源没有定义颜色，系统样式会落到系统蓝"
        )
        XCTAssertEqual(Self.rgb(accent, .light), primary.light, "AccentColor 亮色档应与 AppColors.primary 同值")
        XCTAssertEqual(Self.rgb(accent, .dark), primary.dark, "AccentColor 暗色档应与 AppColors.primary 同值")
    }

    func testPrimaryButtonStyleKeepsItsLabelReadable() throws {
        let white: UInt32 = 0xFFFFFF
        let fill = AppColors.ButtonPalette.primaryFillTone
        let destructive = try XCTUnwrap(AppColors.tones.first { $0.name == "destructive" }?.tone)

        // 暗色危险按钮只过得了大字门槛，所以字号是这条断言成立的前提，一起钉住。
        XCTAssertEqual(AppFonts.primaryButton(), Font.title3.bold(), "主按钮字号变了，暗色危险按钮白字压 #FF453A 只剩 3.41:1，要按正文门槛重判")

        // #749：主按钮底色换成按钮专用的 `primaryFill`，暗色 `#0A6FE0` 让白字过正文门槛，不再靠大字例外。
        XCTAssertGreaterThanOrEqual(Self.contrast(white, fill.light), Self.bodyText)
        XCTAssertGreaterThanOrEqual(Self.contrast(white, fill.dark), Self.bodyText)
        XCTAssertGreaterThanOrEqual(Self.contrast(white, destructive.light), Self.bodyText)
        XCTAssertGreaterThanOrEqual(Self.contrast(white, destructive.dark), Self.largeText)

        // 验红：被换掉的两种底色必须真的算不过，否则上面几条可能在一个恒真的公式上通过。
        XCTAssertLessThan(
            Self.contrast(white, AppColors.Flow.tabSelectedTone.dark), Self.largeText,
            "标签页里 `.borderedProminent` 的暗色底是 tabSelected（纯白），白字压上去看不见"
        )
        XCTAssertLessThan(Self.contrast(white, 0x0A84FF), Self.bodyText, "系统蓝暗色档压常规字重的白字过不了正文门槛")
    }

    func testDisabledPrimaryButtonLabelIsReadable() throws {
        let secondary = try XCTUnwrap(AppColors.tones.first { $0.name == "textSecondary" }?.tone)
        let lightFill = Self.rgb(.systemGray5, .light)
        let darkFill = Self.rgb(.systemGray5, .dark)

        XCTAssertGreaterThanOrEqual(Self.contrast(secondary.light, lightFill), Self.bodyText)
        XCTAssertGreaterThanOrEqual(Self.contrast(secondary.dark, darkFill), Self.bodyText)

        // 验红：登录页原来的不可用态是白字压 systemGray4（约 1.5:1）。
        XCTAssertLessThan(Self.contrast(0xFFFFFF, Self.rgb(.systemGray4, .light)), Self.largeText)
    }

    // MARK: - #749 胶囊按钮的尺寸与成套配色

    /// 看得见的胶囊只有 52pt，可点区靠样式里上下各 6pt 的透明边距凑足 64pt。
    /// 有人把胶囊调高或边距调小时，这一条先红，而不是等真机审计。
    func testCapsuleButtonKeepsTheBlindTouchTargetAroundASmallerCapsule() {
        let metrics = AppButtonMetrics.self
        XCTAssertGreaterThanOrEqual(
            metrics.visibleHeight + 2 * metrics.verticalInset, AppTouchTarget.blindPrimary,
            "胶囊高 + 上下透明边距 < 64pt：盲人端可点区不够"
        )
        XCTAssertLessThan(metrics.visibleHeight, AppTouchTarget.blindPrimary, "定稿 ② 要求看得见的胶囊比可点区矮")
        XCTAssertEqual(metrics.cornerRadius, metrics.visibleHeight / 2, "默认高度时应正好是胶囊")
    }

    func testPressedFillsKeepTheLabelReadable() {
        let white: UInt32 = 0xFFFFFF
        let palette = AppColors.ButtonPalette.self
        for (name, tone) in [("primaryFillPressed", palette.primaryFillPressedTone)] {
            XCTAssertGreaterThanOrEqual(Self.contrast(white, tone.light), Self.bodyText, "\(name) 亮")
            XCTAssertGreaterThanOrEqual(Self.contrast(white, tone.dark), Self.bodyText, "\(name) 暗")
        }
        XCTAssertGreaterThanOrEqual(Self.contrast(white, palette.destructiveFillPressedTone.light), Self.bodyText)
        XCTAssertGreaterThanOrEqual(Self.contrast(white, palette.destructiveFillPressedTone.dark), Self.largeText)

        // 验红：原来的按下态是整块 75% 透明。白字压在 75% 的 `#0058C7`（叠在白底上 ≈ `#4082D5`）上
        // 只有 3.91:1 —— 那是这次改成「底色加深」的理由，公式必须真的拒它。
        XCTAssertLessThan(Self.contrast(0xFFFFFF, 0x4082D5), Self.bodyText)
    }

    /// 求助按钮上的白字不算大字，红底亮暗都要过 4.5:1（11-26 真机深色审计报）。亮色沿用各处原值，外观不变。
    func testHelpButtonFillsKeepSmallWhiteLabelsReadableInBothAppearances() throws {
        let white: UInt32 = 0xFFFFFF
        let palette = AppColors.ButtonPalette.self
        for (name, tone) in [("helpFill", palette.helpFillTone), ("helpPanelFill", palette.helpPanelFillTone)] {
            XCTAssertGreaterThanOrEqual(Self.contrast(white, tone.light), Self.bodyText, "\(name) 亮")
            XCTAssertGreaterThanOrEqual(Self.contrast(white, tone.dark), Self.bodyText, "\(name) 暗")
        }
        let destructive = try XCTUnwrap(AppColors.tones.first { $0.name == "destructive" }?.tone)
        XCTAssertEqual(palette.helpFillTone.light, destructive.light, "亮色要和原来的 destructive 一样")
        XCTAssertEqual(palette.helpPanelFillTone.light, AppColors.Flow.helpTextTone.light, "亮色要和原来的 helpText 一样")
        // 验红：原来暗色用的 `#FF453A` 白字约 3.4:1，公式必须拒它。
        XCTAssertLessThan(Self.contrast(white, 0xFF453A), Self.bodyText)
    }

    func testSecondaryAndNeutralButtonsKeepTheirLabelsReadable() {
        let palette = AppColors.ButtonPalette.self
        let ink = palette.secondaryInkTone
        for fill in [palette.secondaryFillTone, palette.secondaryFillPressedTone] {
            XCTAssertGreaterThanOrEqual(Self.contrast(ink.light, fill.light), Self.bodyText, "次按钮蓝字压浅蓝底（亮）")
            XCTAssertGreaterThanOrEqual(Self.contrast(ink.dark, fill.dark), Self.bodyText, "次按钮蓝字压浅蓝底（暗）")
        }
        let label = (light: Self.rgb(.label, .light), dark: Self.rgb(.label, .dark))
        for fill in [palette.neutralFillTone, palette.neutralFillPressedTone] {
            XCTAssertGreaterThanOrEqual(Self.contrast(label.light, fill.light), Self.bodyText, "灰按钮字（亮）")
            XCTAssertGreaterThanOrEqual(Self.contrast(label.dark, fill.dark), Self.bodyText, "灰按钮字（暗）")
        }

        // 验红：暗色次按钮的字原来就是 `primary` 的 `#0A84FF`，压暗色浅蓝底过不了正文门槛 —— 这是换 `#409CFF` 的理由。
        XCTAssertLessThan(Self.contrast(0x0A84FF, palette.secondaryFillPressedTone.dark), Self.bodyText)
    }

    /// 浅底按钮压页面只有约 1.2:1，低视力用户靠描边认出它是按钮（WCAG 1.4.11 控件边界 3:1）。
    /// 页面底取两种：亮 白 / 分组灰 `#F2F2F7`，暗 黑 / `#1C1C1E`。
    func testButtonOutlinesStandOutFromThePage() {
        let palette = AppColors.ButtonPalette.self
        let lightPages: [UInt32] = [0xFFFFFF, 0xF2F2F7]
        let darkPages: [UInt32] = [0x000000, 0x1C1C1E]
        let boundary = Self.largeText
        for (name, tone) in [("次按钮描边", palette.secondaryInkTone), ("灰按钮描边", palette.neutralStrokeTone), ("主按钮底色", palette.primaryFillTone)] {
            for page in lightPages {
                XCTAssertGreaterThanOrEqual(Self.contrast(tone.light, page), boundary, "\(name) 压亮色页面 #\(String(page, radix: 16))")
            }
            for page in darkPages {
                XCTAssertGreaterThanOrEqual(Self.contrast(tone.dark, page), boundary, "\(name) 压暗色页面 #\(String(page, radix: 16))")
            }
        }
        // 验红：原来「关闭」（`FlowActionButton(.ghost)`）的描边 `#CDD2DC` 压白底只有 1.52:1。
        XCTAssertLessThan(Self.contrast(AppColors.Flow.ghostStrokeTone.light, 0xFFFFFF), boundary)
    }

    // MARK: - #971 订单流程藏青主按钮与约跑页选中格

    /// 订单流程主按钮（`PrimaryButton(tone: .navy)`、`FlowActionButton(.primary)`、`BlindOrderStageButton`）
    /// 与约跑页选中的日期 / 时段都是藏青实心 + 白字；选中时段的第二行小字是 `onNavySecondary`。
    /// 按下态是藏青 85% 不透明压在页面底上。
    func testNavyOrderFlowFillsKeepTheirLabelsReadable() {
        let white: UInt32 = 0xFFFFFF
        let navy = AppColors.Flow.navyTone
        let secondary = AppColors.Flow.onNavySecondaryTone
        let page = AppColors.Flow.pageTone
        let surface = AppColors.Flow.surfaceTone
        for (style, fill) in [("亮", navy.light), ("暗", navy.dark)] {
            XCTAssertGreaterThanOrEqual(Self.contrast(white, fill), Self.bodyText, "白字压藏青（\(style)）")
            XCTAssertGreaterThanOrEqual(Self.contrast(secondary.light, fill), Self.bodyText, "选中时段小字压藏青（\(style)）")
        }
        for (style, fill, under) in [
            ("亮 · 页面底", navy.light, page.light),
            ("暗 · 页面底", navy.dark, page.dark),
            ("暗 · 卡片底", navy.dark, surface.dark)
        ] {
            XCTAssertGreaterThanOrEqual(
                Self.contrast(white, Self.blend(fill, over: under, alpha: 0.85)), Self.bodyText, "按下态白字（\(style)）"
            )
        }
        // 验红：原陪跑员端黄色主按钮若直接换白字只有约 1.64:1 —— 公式确实能判出不达标。
        XCTAssertLessThan(Self.contrast(white, AppColors.Flow.ctaTone.light), Self.largeText)
    }

    /// 约跑页选中的日期 / 时段：选中边界（WCAG 1.4.11，3:1）压亮、暗两种卡片底都看得出。
    /// 暗色藏青填充压 `#1C1C1E` 只有 1.46:1，所以暗色靠浅藏青描边 `navySelectionStroke` 撑住。
    func testNavySelectionBoundaryIsVisibleOnBothCardSurfaces() {
        let boundary = 3.0
        let surface = AppColors.Flow.surfaceTone
        let navy = AppColors.Flow.navyTone
        let stroke = AppColors.Flow.navySelectionStrokeTone
        XCTAssertGreaterThanOrEqual(Self.contrast(navy.light, surface.light), boundary, "亮色：藏青填充压白卡")
        XCTAssertGreaterThanOrEqual(Self.contrast(stroke.light, surface.light), boundary, "亮色：选中描边压白卡")
        XCTAssertGreaterThanOrEqual(Self.contrast(stroke.dark, surface.dark), boundary, "暗色：选中描边压深色卡")
        // 验红：暗色若描边也用藏青，边界看不出 —— 这正是单独设描边色的理由。
        XCTAssertLessThan(Self.contrast(navy.dark, surface.dark), boundary)
    }

    /// 订单流程主按钮是藏青（#971）。有人把 `FlowActionButton(.primary)` 改回黄色或亮蓝时这条先红。
    func testFlowActionPrimaryFillIsNavy() {
        XCTAssertEqual(FlowActionButton("x", style: .primary) {}.fillColor, AppColors.Flow.navy)
        XCTAssertEqual(FlowActionButton("x", style: .raisedPrimary) {}.fillColor, AppColors.Flow.navy)
        // 提交中按可用态画：调用方把 isEnabled 与 isLoading 一起置反时，仍是藏青，不是灰底。
        XCTAssertEqual(FlowActionButton("x", isLoading: true, isEnabled: false) {}.fillColor, AppColors.Flow.navy)
        XCTAssertNotEqual(FlowActionButton("x", isEnabled: false) {}.fillColor, AppColors.Flow.navy)
    }

    /// `primarySolidSurface`：白字压在上面的主色实心底（接单页说明卡的圆底、注册身份页的序号圈与按钮底，#618）。
    ///
    /// #585 加它时以为陪跑员成就页的审计守着，把它改回 `primary` 审计照样通过 —— 成就页早就不用它了。
    /// 所以这里**解析这个 `Color` 本身**，不读旁边的取值表：定义改回 `primary` 时暗色白字只剩约 3.65:1，这条会红。
    func testPrimarySolidSurfaceKeepsWhiteTextReadable() {
        let white: UInt32 = 0xFFFFFF
        let surface = UIColor(AppColors.primarySolidSurface)
        let primary = UIColor(AppColors.primary)

        for style in [UIUserInterfaceStyle.light, .dark] {
            let ratio = Self.contrast(white, Self.rgb(surface, style))
            XCTAssertGreaterThanOrEqual(
                ratio, Self.bodyText,
                "\(style == .dark ? "暗" : "亮")色模式下白字压在 primarySolidSurface 上只有 \(String(format: "%.2f", ratio)):1"
            )
        }
        XCTAssertNotEqual(Self.rgb(surface, .dark), Self.rgb(primary, .dark), "primarySolidSurface 暗色档不能等于 primary")
        // 验红：错误实现（暗色用 `primary`）必须真的算不过 4.5，否则上面的断言可能恒真。
        XCTAssertLessThan(Self.contrast(white, Self.rgb(primary, .dark)), Self.bodyText, "primary 暗色档压白字本该不达标")
    }

    // MARK: - 辅助

    /// 前景色按 `alpha` 不透明度叠在背景色上的结果（逐通道线性混合，与屏幕合成一致）。
    private static func blend(_ foreground: UInt32, over background: UInt32, alpha: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let top = Double((foreground >> UInt32(shift)) & 0xFF)
            let bottom = Double((background >> UInt32(shift)) & 0xFF)
            return result | UInt32((top * alpha + bottom * (1 - alpha)).rounded()) << UInt32(shift)
        }
    }

    private static func primaryTone() throws -> AppColors.Tone {
        try XCTUnwrap(AppColors.tones.first { $0.name == "primary" }?.tone)
    }

    private static func rgb(_ color: UIColor, _ style: UIUserInterfaceStyle) -> UInt32 {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func channel(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return channel(red) << 16 | channel(green) << 8 | channel(blue)
    }

    /// https://www.w3.org/TR/WCAG21/#dfn-contrast-ratio
    private static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        func luminance(_ rgb: UInt32) -> Double {
            let channels = [16, 8, 0].map { shift -> Double in
                let raw = Double((rgb >> UInt32(shift)) & 0xFF) / 255
                return raw <= 0.03928 ? raw / 12.92 : pow((raw + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }
        let (high, low) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
        return (high + 0.05) / (low + 0.05)
    }
}
