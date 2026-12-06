import XCTest
@testable import blindRun

/// 两端「跑步中 / 跑完了」整屏版的颜色（`docs/ui/mockups/run-screen-fullbleed-20261201/`，同日装机后改成全用 App 已有取值）。
/// 字直接压在页底上，没有卡片垫着，所以每一对都按页底算。公式与阈值复用 `LowVisionChannelTests`。
final class RunScreenColorContrastTests: XCTestCase {
    private typealias Palette = RunScreenPalette

    private func assertContrast(
        _ name: String, _ foreground: Palette.Tone, on background: Palette.Tone, atLeast minimum: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let light = LowVisionChannelTests.contrastRatio(foreground.light, background.light)
        XCTAssertGreaterThanOrEqual(light, minimum, "\(name) 亮色只有 \(String(format: "%.2f", light)):1", file: file, line: line)
        let dark = LowVisionChannelTests.contrastRatio(foreground.dark, background.dark)
        XCTAssertGreaterThanOrEqual(dark, minimum, "\(name) 暗色只有 \(String(format: "%.2f", dark)):1", file: file, line: line)
    }

    func testTextAndNumbersAreReadableOnThePage() {
        let body = LowVisionChannelTests.minimumContrast
        assertContrast("主文字", Palette.primaryTextTone, on: Palette.pageTone, atLeast: body)
        assertContrast("标签", Palette.labelTone, on: Palette.pageTone, atLeast: body)
        assertContrast("里程（靛蓝）", Palette.distanceTone, on: Palette.pageTone, atLeast: body)
        assertContrast("用时（琥珀）", Palette.durationTone, on: Palette.pageTone, atLeast: body)
        assertContrast("配速（青）", Palette.paceTone, on: Palette.pageTone, atLeast: body)
    }

    /// 图标与控件边界要 3:1（WCAG 1.4.11）：两侧圆键靠蓝描边，进度条、进度圈靠强调色。
    func testKeysAndAccentsStandOut() {
        assertContrast("圆键上的蓝图标", Palette.keyInkTone, on: Palette.keyFillTone, atLeast: 3)
        assertContrast("圆键描边", Palette.keyInkTone, on: Palette.pageTone, atLeast: 3)
        assertContrast("中间键外形", Palette.mainKeyTone, on: Palette.pageTone, atLeast: 3)
        assertContrast("青色进度", Palette.runningAccentTone, on: Palette.pageTone, atLeast: 3)
        assertContrast("绿色进度", Palette.finishedAccentTone, on: Palette.pageTone, atLeast: 3)
        let white = Palette.Tone(light: 0xFFFFFF, dark: 0xFFFFFF)
        assertContrast("藏青键上的白图标", white, on: Palette.mainKeyTone, atLeast: 3)
        assertContrast("亮起圆键上的白图标", white, on: Palette.keyOnTone, atLeast: 3)
        // 真机审计按 4.5 判这枚圆（黑页底 vs 圆面）和圆上的白图标：两头都要过（#1079）。
        let darkMain = LowVisionChannelTests.contrastRatio(Palette.mainKeyTone.dark, Palette.pageTone.dark)
        XCTAssertGreaterThanOrEqual(darkMain, LowVisionChannelTests.minimumContrast, "暗色中间键压页底只有 \(darkMain):1")
        let darkIcon = LowVisionChannelTests.contrastRatio(white.dark, Palette.mainKeyTone.dark)
        XCTAssertGreaterThanOrEqual(darkIcon, LowVisionChannelTests.minimumContrast, "暗色中间键上的白图标只有 \(darkIcon):1")
    }

    /// 验红：亮色档的深色字压在暗色页底上必须不达标，圆键浅蓝底不加描边也必须不达标 —— 防止公式恒真，也说明描边不能省。
    func testTheFormulaRejectsWrongPairs() {
        XCTAssertLessThan(
            LowVisionChannelTests.contrastRatio(Palette.distanceTone.light, Palette.pageTone.dark),
            LowVisionChannelTests.minimumContrast
        )
        XCTAssertLessThan(LowVisionChannelTests.contrastRatio(Palette.keyFillTone.light, Palette.pageTone.light), 3)
        XCTAssertLessThan(LowVisionChannelTests.contrastRatio(Palette.keyFillTone.dark, Palette.pageTone.dark), 3)
    }
}
