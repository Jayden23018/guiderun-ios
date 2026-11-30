import XCTest
@testable import blindRun

/// 星火页卡片里的彩色字（设计稿 v2，负责人 2026-11-29 批准）：陪跑员橙、跑者蓝的加深一档压在小格
/// `Flow.surfaceSubtle` 上，「正在同行」那行青字压在白卡 `Flow.surface` 上。亮暗各算一次 4.5:1。
/// 公式与阈值复用 `LowVisionChannelTests`。
final class XinghuoColorContrastTests: XCTestCase {
    func testCardNumbersAreReadableOnTheirTiles() {
        let tile = AppColors.Flow.surfaceSubtleTone
        for (name, tone) in [("volunteerNumber", AppColors.Xinghuo.volunteerNumberTone),
                             ("runnerNumber", AppColors.Xinghuo.runnerNumberTone)] {
            assertReadable(name, tone, on: tile)
        }
    }

    func testRopeLineIsReadableOnTheCard() {
        assertReadable("ropeText", AppColors.Xinghuo.ropeTextTone, on: AppColors.Flow.surfaceTone)
    }

    /// 地图上的区名、人数、省名（设计稿 v3）：字外面描一圈底色（亮色 `Flow.surface` 白、暗色 `Flow.page` 黑），
    /// 不管压在哪一档颜色上，读到的都是「字对描边」。所以对描边色算 4.5:1。
    func testRegionLabelsAreReadableOnTheirHalo() {
        let halo = AppColors.Tone(light: AppColors.Flow.surfaceTone.light, dark: AppColors.Flow.pageTone.dark)
        assertReadable("regionLabel", AppColors.Xinghuo.regionLabelTone, on: halo)
        assertReadable("emptyLabel", AppColors.Xinghuo.emptyLabelTone, on: halo)
        assertReadable("highlight", AppColors.Xinghuo.highlightTone, on: halo)
    }

    /// 卡片上「全部 N 个区 ›」用 `highlight` 写在白卡 / 暗色卡上。
    func testShowAllLinkIsReadableOnTheCard() {
        assertReadable("highlight", AppColors.Xinghuo.highlightTone, on: AppColors.Flow.surfaceTone)
    }

    /// 验红一：地图图形那一档（饱和橙蓝）当字用是不达标的 —— 卡片里的数字必须用加深的一档，
    /// 有人图省事把 `volunteerGlowTone` 拿去给数字上色时这条会提醒他。
    func testMapGraphicColoursAreTooLightForText() {
        let ratio = LowVisionChannelTests.contrastRatio(AppColors.Xinghuo.volunteerGlowTone.light,
                                                         AppColors.Flow.surfaceSubtleTone.light)
        XCTAssertLessThan(ratio, LowVisionChannelTests.minimumContrast)
    }

    /// 验红二：亮色档压暗色小格必须不达标 —— 防止暗色直接沿用亮色，也防止公式恒真。
    func testLightNumberTonesFailOnTheDarkTile() {
        for (name, tone) in AppColors.Xinghuo.numberTones {
            XCTAssertLessThan(
                LowVisionChannelTests.contrastRatio(tone.light, AppColors.Flow.surfaceSubtleTone.dark),
                LowVisionChannelTests.minimumContrast,
                "\(name) 的亮色值压在暗色小格上不该达标，暗色档必须单独取值"
            )
        }
    }

    private func assertReadable(_ name: String, _ tone: AppColors.Tone, on surface: AppColors.Tone,
                                file: StaticString = #filePath, line: UInt = #line) {
        let light = LowVisionChannelTests.contrastRatio(tone.light, surface.light)
        XCTAssertGreaterThanOrEqual(light, LowVisionChannelTests.minimumContrast,
                                    "\(name) 亮色只有 \(String(format: "%.2f", light)):1", file: file, line: line)
        let dark = LowVisionChannelTests.contrastRatio(tone.dark, surface.dark)
        XCTAssertGreaterThanOrEqual(dark, LowVisionChannelTests.minimumContrast,
                                    "\(name) 暗色只有 \(String(format: "%.2f", dark)):1", file: file, line: line)
    }
}
