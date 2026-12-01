import XCTest
@testable import blindRun

/// 两端「跑步中 / 跑完了」整屏版的颜色（负责人 2026-12-01 定稿，`docs/ui/mockups/run-screen-fullbleed-20261201/`）。
/// 字直接压在页底上，没有卡片垫着，所以每一对都按页底算。公式与阈值复用 `LowVisionChannelTests`。
final class RunScreenColorContrastTests: XCTestCase {
    private typealias Palette = RunScreenPalette
    private let pages = [("跑步中", Palette.runningPageTone), ("跑完了", Palette.finishedPageTone)]

    private func assertContrast(
        _ name: String, _ foreground: Palette.Tone, on background: Palette.Tone, atLeast minimum: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let light = LowVisionChannelTests.contrastRatio(foreground.light, background.light)
        XCTAssertGreaterThanOrEqual(light, minimum, "\(name) 亮色只有 \(String(format: "%.2f", light)):1", file: file, line: line)
        let dark = LowVisionChannelTests.contrastRatio(foreground.dark, background.dark)
        XCTAssertGreaterThanOrEqual(dark, minimum, "\(name) 暗色只有 \(String(format: "%.2f", dark)):1", file: file, line: line)
    }

    func testTextIsReadableOnBothPages() {
        for (page, tone) in pages {
            assertContrast("\(page) 主文字", Palette.primaryTextTone, on: tone, atLeast: LowVisionChannelTests.minimumContrast)
            assertContrast("\(page) 标签", Palette.labelTone, on: tone, atLeast: LowVisionChannelTests.minimumContrast)
        }
    }

    func testInkOnAccentAndOnKeysIsReadable() {
        assertContrast("青色上的字", Palette.onAccentTone, on: Palette.runningAccentTone, atLeast: LowVisionChannelTests.minimumContrast)
        assertContrast("绿色上的字", Palette.onAccentTone, on: Palette.finishedAccentTone, atLeast: LowVisionChannelTests.minimumContrast)
        assertContrast("圆键上的图标", Palette.primaryTextTone, on: Palette.keyFillTone, atLeast: LowVisionChannelTests.minimumContrast)
    }

    /// 控件边界与图形要 3:1（WCAG 1.4.11）：圆键靠描边、进度条和连绳靠强调色。
    func testKeyStrokeAndAccentStandOutFromThePage() {
        for (page, tone) in pages {
            assertContrast("\(page) 圆键描边", Palette.keyStrokeTone, on: tone, atLeast: 3)
        }
        assertContrast("青色进度条", Palette.runningAccentTone, on: Palette.runningPageTone, atLeast: 3)
        assertContrast("绿色进度条", Palette.finishedAccentTone, on: Palette.finishedPageTone, atLeast: 3)
    }

    /// 验红：亮色档的深色字压在暗色页底上必须不达标，圆键底色不加描边也必须不达标 —— 防止公式恒真，也说明描边不能省。
    func testTheFormulaRejectsWrongPairs() {
        XCTAssertLessThan(
            LowVisionChannelTests.contrastRatio(Palette.primaryTextTone.light, Palette.runningPageTone.dark),
            LowVisionChannelTests.minimumContrast
        )
        XCTAssertLessThan(LowVisionChannelTests.contrastRatio(Palette.keyFillTone.light, Palette.runningPageTone.light), 3)
        XCTAssertLessThan(LowVisionChannelTests.contrastRatio(Palette.keyFillTone.dark, Palette.runningPageTone.dark), 3)
    }
}
