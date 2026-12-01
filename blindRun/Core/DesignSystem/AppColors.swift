import SwiftUI
import UIKit

// MARK: - App Colors

/// 语义色。**亮色模式下不用 iOS 系统语义色**，暗色模式下用。
///
/// 起因是实测：`systemOrange` 压在白底上只有 **2.20:1**、`systemGreen` **2.22:1**、
/// `systemRed` **3.55:1**、`systemBlue` **4.02:1** —— 正文阈值是 4.5:1（WCAG 1.4.3），
/// 四个全部不达标，而 `warning` 在本 App 里标的全是阻断提示。同一批颜色在**暗色模式下全部合格**
/// （10.22 / 10.39 / 6.16 / 5.76），所以问题只在亮色模式，暗色维持系统色不动 ——
/// 系统色随 iOS 版本微调，能不接管就不接管。
///
/// 这不是「顺手调深一点」：`VisionLevel.LOW_VISION` 在数据模型里是一等公民，
/// 低视力用户是本 App 的目标用户而不是边缘情况。对他们来说 2.20:1 的橙色阻断提示等于没有提示。
///
/// ⚠️ 改这里的任何取值，先跑 `LowVisionChannelTests` —— 它按 WCAG 相对亮度公式重算，
/// 在**四种组合**（亮/白底、亮/次级底、暗/黑底、暗/次级底）上都要求 ≥ 4.5:1。
/// 靠肉眼看「够深了吧」是这条缺陷第一次出现的原因。
///
/// 2026-09-21 改名：此前这里写的是 `AppColorContrastTests`，**全仓不存在这个类型** ——
/// 照着去跑只会「找不到就跳过」，而这行字的全部作用就是拦住凭肉眼改色值。
/// 指向一个不存在的检查，比不写更糟：它让人以为有东西在守着。
enum AppColors {
    /// 每个语义色的亮/暗两套取值，测试直接读这张表。
    ///
    /// 单独抽出来是为了让检查能覆盖**取值本身**而不是覆盖 `Color`——
    /// `Color` 要解析成 RGB 得先过 `UITraitCollection`，那在单测里是个不稳定的依赖。
    struct Tone {
        let light: UInt32
        let dark: UInt32
    }

    static let tones: [(name: String, tone: Tone)] = [
        ("primary", Tone(light: 0x0058C7, dark: 0x0A84FF)),
        ("destructive", Tone(light: 0xC81E14, dark: 0xFF453A)),
        ("warning", Tone(light: 0xB25000, dark: 0xFF9F0A)),
        ("success", Tone(light: 0x1B7F3B, dark: 0x30D158)),
        ("textSecondary", Tone(light: 0x5C5C61, dark: 0xAEAEB2)),
    ]

    static let primary = dynamic(0x0058C7, 0x0A84FF)
    static let destructive = dynamic(0xC81E14, 0xFF453A)
    static let warning = dynamic(0xB25000, 0xFF9F0A)
    static let success = dynamic(0x1B7F3B, 0x30D158)

    /// 次级文本。系统的 `secondaryLabel` 在亮色下只有 3.26:1 —— 它是给「可以看不清」的
    /// 装饰性文本准备的，而本 App 用它承载状态说明和位置摘要，那是必须读得清的内容。
    ///
    /// 「增强对比度」打开时并到主文字（`label`），与 `Flow.secondaryText`、`HighContrastText` 同一个办法（#579）：
    /// 用户显式要求增强时给到最高那一档。此前这里只看明暗，跑后记录等用 `AppColors` 的页面开了开关也没有变化。
    static let textSecondary = Color(uiColor: textSecondaryUIColor)

    /// `textSecondary` 的动态 `UIColor`，单独暴露给用例按 trait 解析（理由同 `tones`）。
    static let textSecondaryUIColor = UIColor { traits in
        if traits.accessibilityContrast == .high { return UIColor.label.resolvedColor(with: traits) }
        return UIColor(rgb: traits.userInterfaceStyle == .dark ? 0xAEAEB2 : 0x5C5C61)
    }

    /// 原是语音下单那块占满内容区的蓝底（旧下单页 `BlindBookingView.voiceStatusBlock`，#810 已删），现在常用地点页等处沿用。
    ///
    /// **它是背景色，所以不进 `tones`。** 那张表验的是「这个色当前景压在两种背景上」，
    /// 而这个色从不当前景 —— 硬塞进去只会得到一条方向反了的断言（暗色值压在纯黑上
    /// 只有 2.6:1，会把一个正确的取值判成不达标）。它自己的检查在
    /// `LowVisionChannelTests.testVoiceStageSurfaceKeepsWhiteTextReadable`：白字压在
    /// 它上面，亮暗两套都要过 4.5:1。
    ///
    /// 暗色**不能**沿用 `primary` 的 `#0A84FF`：白字压上去只有 3.65:1，正文不达标。
    /// 而这一块是**整个内容区**而不是一枚按钮，大面积亮蓝在暗色下也刺眼。
    /// `#0B4DA2` 白字 8.08:1。
    static let voiceStageSurface = dynamic(voiceStageSurfaceTone.light, voiceStageSurfaceTone.dark)

    /// `voiceStageSurface` 的取值，单独暴露给对比度用例 —— 理由同 `tones`：
    /// `Color` 要解析成 RGB 得先过 `UITraitCollection`，那在单测里是个不稳定的依赖。
    static let voiceStageSurfaceTone = Tone(light: 0x0058C7, dark: 0x0B4DA2)

    /// 主色实心面，上面压白色**正文**（接单页三张说明卡的圆底图标、注册身份页的序号圈与按钮底）。取值同 `voiceStageSurface`。
    /// 不能直接用 `primary`：暗色 `#0A84FF` 白字 3.65:1，只够 `PrimaryButton` 那种 20pt 粗体大字。
    /// 自己的检查在 `PrimaryButtonContrastTests.testPrimarySolidSurfaceKeepsWhiteTextReadable`（#618）：
    /// 解析的是这个 `Color` 本身，改回 `primary` 会红。
    static let primarySolidSurface = voiceStageSurface

    /// 志愿者「可服务」已开启时那条状态条的绿底（`VolunteerAvailabilitySlider`）。
    ///
    /// **和 `voiceStageSurface` 完全同一个形状，所以同样不进 `tones`**：它是背景，
    /// 白字压在它上面，而那张表验的是「这个色当前景压在两种背景上」。
    ///
    /// 🔴 **暗色不能沿用 `success` 的 `#30D158`：白字压上去只有 2.02:1**，
    /// 正文阈值是 4.5:1（WCAG 1.4.3）—— 那是本文件顶部点名的同一类缺陷
    /// （`systemGreen` 压白底 2.22:1）换了个方向又来一次。而这条状态条是志愿者首屏
    /// **底部唯一的常驻控件**，它读不清等于「我到底开没开」这件事没有视觉答案。
    /// 亮色 `#1B7F3B` 白字 5.07:1，暗色 `#0F5C2E` 白字 8.11:1。
    ///
    /// 自己的检查在 `LowVisionChannelTests.testAvailabilityOnSurfaceKeepsWhiteTextReadable`。
    static let availabilityOnSurfaceTone = Tone(light: 0x1B7F3B, dark: 0x0F5C2E)

    static let availabilityOnSurface = dynamic(
        availabilityOnSurfaceTone.light,
        availabilityOnSurfaceTone.dark
    )

    /// 陪跑员首页底部「接单中 · 进入接单」那枚胶囊（首页 v3，负责人 2026-11-04 定稿，#694）。
    ///
    /// 浅底深字，不再是饱和绿底白字：v3 把首页底部从一条压在内容上的绿色通栏换成白色底座里的一枚胶囊。
    /// 亮色取样例原值 `#E3F2E7` / `#155E2C`（6.79:1）。暗色沿用接单页胶囊那一对
    /// （`Flow.acceptingBackgroundTone` / `Flow.acceptingTextTone` 的暗色档）`#10381F` / `#7BD99E`（7.63:1）。
    /// 背景色不进 `tones`（理由同 `availabilityOnSurface`）。
    /// 检查在 `AvailabilityPillContrastTests.testAvailabilityPillTextReadableOnItsSurface`。
    static let availabilityPillSurfaceTone = Tone(light: 0xE3F2E7, dark: 0x10381F)
    static let availabilityPillTextTone = Tone(light: 0x155E2C, dark: 0x7BD99E)

    static let availabilityPillSurface = dynamic(
        availabilityPillSurfaceTone.light,
        availabilityPillSurfaceTone.dark
    )
    static let availabilityPillText = dynamic(
        availabilityPillTextTone.light,
        availabilityPillTextTone.dark
    )

    /// 陪跑员首页 v3 的卡名色与页顶天蓝渐变（负责人 2026-11-04 看真机截图后要求：陪伴时长天青、
    /// 连续陪跑与评分两种颜色分开、页顶要有天蓝渐变）。**只给首页卡片用**，不当全局语义色。
    ///
    /// 卡名色是 15pt semibold 的**字**，压在白卡（亮）/ `#1C1C1E` 卡（暗）上，要 4.5:1：
    /// 天青 6.25 / 8.11、橙 5.18 / 7.29、琥珀 5.43 / 9.25。亮色取样例 `home-v3.html` 原值。
    /// 渐变是纯背景（上面压的是 `label` 色大标题，亮暗都在 15:1 以上），不设门槛。
    /// 检查在 `VolunteerHomeColorContrastTests`。
    enum VolunteerHome {
        static let durationTealTone = Tone(light: 0x0A6B72, dark: 0x4FC3CC)
        static let streakOrangeTone = Tone(light: 0xC2410C, dark: 0xFF8A4C)
        static let ratingAmberTone = Tone(light: 0x9A5B00, dark: 0xF0B54A)
        /// 「连续陪跑」跑步数据页的里程靛蓝（#710 定稿 `run-data-final.html` 原值；暗色 6.7:1）。
        static let distanceIndigoTone = Tone(light: 0x3D4FB8, dark: 0x8C9BFF)
        static let skyTopTone = Tone(light: 0xCFE3F7, dark: 0x0F2033)
        static let skyMidTone = Tone(light: 0xE7EEF6, dark: 0x0A121C)

        static let cardTitleTones: [(name: String, tone: Tone)] = [
            ("durationTeal", durationTealTone),
            ("streakOrange", streakOrangeTone),
            ("ratingAmber", ratingAmberTone),
            ("distanceIndigo", distanceIndigoTone)
        ]

        static let durationTeal = dynamic(durationTealTone.light, durationTealTone.dark)
        static let streakOrange = dynamic(streakOrangeTone.light, streakOrangeTone.dark)
        static let ratingAmber = dynamic(ratingAmberTone.light, ratingAmberTone.dark)
        static let distanceIndigo = dynamic(distanceIndigoTone.light, distanceIndigoTone.dark)

        /// 写在天青实心横条里的字（服务成就页「本月」那一格）：亮色天青压白字 6.25:1，
        /// 暗色天青 `#4FC3CC` 偏浅、白字只有 2.10:1，所以压黑字 10.01:1。
        /// 背景是 `durationTeal`，检查在 `VolunteerSecondaryPagesTests.testDurationBarInkIsReadableOnTheTealBar`。
        static let onDurationTealTone = Tone(light: 0xFFFFFF, dark: 0x000000)
        static let onDurationTeal = dynamic(onDurationTealTone.light, onDurationTealTone.dark)

        /// 陪跑日历五档：第 0 档是「没跑」，1–4 档按当天公里由浅到深（亮色取定稿原值）。
        ///
        /// **只当图形用，不承载唯一信息**：卡上有陪跑天数，读屏摘要与 AX3 以上的按月列表给出每月天数。
        /// 硬约束只有一条：跑过的格子（1–4 档）**都要比**没跑的格子深（亮色）/ 亮（暗色），
        /// 且相邻两档明暗单调 —— 不然「多」看起来比「少」还浅。`VolunteerHomeColorContrastTests` 钉住。
        static let calendarLevelTones: [Tone] = [
            Tone(light: 0xECE7E2, dark: 0x2C2C2E),
            Tone(light: 0xF7CDAE, dark: 0x5C2E12),
            Tone(light: 0xEE9D66, dark: 0x8F4519),
            Tone(light: 0xD4682B, dark: 0xD2611F),
            Tone(light: 0x9E3F0D, dark: 0xFF8A4C)
        ]
        static let skyTop = dynamic(skyTopTone.light, skyTopTone.dark)
        static let skyMid = dynamic(skyMidTone.light, skyMidTone.dark)
    }

    /// 跑步记录列表与两端跑后详情的数字色（负责人 2026-11-07 批准「数字照健身上色」，#823）。
    ///
    /// **只是别名，不新增取值**：琥珀 / 靛蓝 / 天青 / 橙取 `VolunteerHome` 已批准的四色，绿取 `success`。
    /// 用法照健身：时间琥珀、距离靛蓝、配速天青、步数与步频橙、爬升绿。颜色只是冗余线索，每个数字都有灰色标签。
    /// 数字是字，压白卡 / `#1C1C1E` 卡都要 4.5:1，由 `RunRecordMetricColorContrastTests` 钉住。
    enum RunRecordMetric {
        static let timeAmberTone = VolunteerHome.ratingAmberTone
        static let distanceIndigoTone = VolunteerHome.distanceIndigoTone
        static let paceTealTone = VolunteerHome.durationTealTone
        static let cadenceOrangeTone = VolunteerHome.streakOrangeTone
        /// 与 `tones` 里的 `success` 同值（用例对撞）。
        static let climbGreenTone = Tone(light: 0x1B7F3B, dark: 0x30D158)

        static let tones: [(name: String, tone: Tone)] = [
            ("timeAmber", timeAmberTone),
            ("distanceIndigo", distanceIndigoTone),
            ("paceTeal", paceTealTone),
            ("cadenceOrange", cadenceOrangeTone),
            ("climbGreen", climbGreenTone)
        ]

        static let timeAmber = VolunteerHome.ratingAmber
        static let distanceIndigo = VolunteerHome.distanceIndigo
        static let paceTeal = VolunteerHome.durationTeal
        static let cadenceOrange = VolunteerHome.streakOrange
        static let climbGreen = AppColors.success
    }

    /// 语音输入框的麦克风按钮「正在录音」时的底色（`VoiceTextField`），上面是白色麦克风图标。
    ///
    /// **同 `availabilityOnSurface` 的形状**：语义色当背景、白色压在上面，所以不进 `tones`。
    /// 🔴 暗色不能沿用 `warning` 的 `#FF9F0A`：白图标压上去只有 **2.06:1**，低于图形对象的 3:1（WCAG 1.4.11），
    /// 低视力用户在暗色下看不出「正在录音」（#562）。`warning` 本身暗色要亮，因为它在别处当文字压黑底。
    /// 亮暗都取 `#B25000`（亮色 `warning` 同值）：白图标 5.20:1，按钮压黑底 4.04:1、压 `#1C1C1E` 3.27:1。
    /// 自己的检查在 `LowVisionChannelTests.testRecordingSurfaceKeepsWhiteIconReadable`。
    static let recordingSurfaceTone = Tone(light: 0xB25000, dark: 0xB25000)

    static let recordingSurface = dynamic(recordingSurfaceTone.light, recordingSurfaceTone.dark)

    /// 陪跑进行中那一屏铺满的深灰底（`BlindActiveRunView`）。
    ///
    /// **亮暗两套取同一个值，是全 App 唯一一处不跟随系统外观的表面。** 理由不是审美：
    /// 这一屏是跑动中**户外**看的，内容只有几个巨数字 —— 深底白字在阳光下的可读性
    /// 远好于白底黑字（大面积白在户外会整片泛光，低视力用户尤其受影响）。
    /// 设计规格 `docs/research/blind-runner-ui-reference-study-20260915.md` §27 也把它锁成
    /// 「深灰而非纯黑」：纯黑会让 OLED 上的字出现拖影，`#1C1C1E` 正是系统在暗色下用的那一档。
    ///
    /// **它是背景色，所以不进 `tones`**（同 `voiceStageSurface` 的理由：那张表验的是
    /// 「这个色当前景压在两种背景上」，而它从不当前景）。它自己的检查在
    /// `LowVisionChannelTests` —— 白字与次级灰字压上去都要过 4.5:1。
    ///
    /// ⛔ **这里不会出现柠檬绿 `#D7FF3E`。** 那个色到今天为止**只存在于调研文档的提议里**，
    /// 代码中零处使用。就算将来引入，它也只属于「能按的东西」，而这一屏能按的是红色求助块
    /// —— 主数字用白（§28.1：行动色不与语义色混用，用它做主数字会稀释「哪里能按」这条线索）。
    static let activeRunSurface = dynamic(activeRunSurfaceTone.light, activeRunSurfaceTone.dark)

    /// `activeRunSurface` 的取值，单独暴露给对比度用例，理由同上。
    static let activeRunSurfaceTone = Tone(light: 0x1C1C1E, dark: 0x1C1C1E)

    /// 压在 `activeRunSurface` 上的次级文字（指标标签、顶部状态行）。
    ///
    /// **不能用 `textSecondary`**：那个色是为系统的亮/暗两种背景调的，亮色那一档 `#5C5C61`
    /// 压在 `#1C1C1E` 上只有 **2.56:1** —— 而这一屏在亮色模式下**底色仍然是深灰**，
    /// 于是整排标签会在亮色模式下糊掉。规格里那个 `#8A8A8F` 压 `#1C1C1E` 是 **4.95:1**。
    /// （两个数都按 WCAG 相对亮度公式手算，`LowVisionChannelTests` 会重算一遍钉住。）
    static let activeRunSecondaryText = dynamic(activeRunSecondaryTextTone.light, activeRunSecondaryTextTone.dark)

    static let activeRunSecondaryTextTone = Tone(light: 0x8A8A8F, dark: 0x8A8A8F)

    /// 陪跑中那块贴底的求助红块。同样亮暗同值，理由和上面那条是同一个，只是更隐蔽：
    ///
    /// 🔴 `destructive` 的**亮色档** `#C81E14` 压在 `#1C1C1E` 上只有 **2.96:1** ——
    /// 卡在 WCAG 1.4.11（用来识别控件边界的非文本内容要 3:1）线**下面**。
    /// 底色固定成深灰之后，跟随系统外观的红在亮色模式下就成了「深红压深灰」，
    /// 块的边界对低视力用户糊掉。暗色档 `#FF453A` 压同一个底是 4.99:1。
    ///
    /// 这不是理论问题：这块是陪跑中屏幕上**唯一**的控件，边界看不见等于这一屏没有可按的东西。
    /// 白色 31pt 粗体压在 `#FF453A` 上是 3.41:1 —— 按 WCAG 大字阈值（3:1）达标，
    /// 且与全 App 暗色模式下每一个 `PrimaryButton(isDestructive:)` 完全一致，不是新引入的取值。
    static let activeRunDestructive = dynamic(activeRunDestructiveTone.light, activeRunDestructiveTone.dark)

    static let activeRunDestructiveTone = Tone(light: 0xFF453A, dark: 0xFF453A)

    // MARK: 跑后运动记录（DECISIONS D8）

    /// 跑后记录的五个颜色。浅色取值是项目负责人定的（D8），深色取值按对比度补。
    ///
    /// **它们都不是正文色，所以不进 `tones`**（那张表按正文 4.5:1 卡，这里一个都过不了，也不该过）。
    /// 各自的用途决定了该用哪条线来验，检查在 `LowVisionChannelTests.testRunRecordPalette…`：
    /// - `tactileYellow`：**只当底色**，上面压黑字（12.32:1，亮暗同值）。
    /// - 其余四个：图形（路线、配速条、图标底），按 WCAG 1.4.11 的 3:1。
    ///
    /// ⚠️ 浅色下 `ropeOrange` 2.87、`paceMid` 2.61、`paceSlow` 1.88 压白底**都不到 3:1** ——
    /// 不能单独压在白底上当唯一的信息载体。阶段 4 的地图路线有白色描边，它们要对着描边与底图判，
    /// 且配速信息另有数字冗余（HANDOFF §7）。这是 D8 的取值，不在这里改。
    /// `paceFast` 的深色原值 `#3558F0` 压 `#1C1C1E` 只有 3.08，贴线，换成 `#5B7CFA`（4.63）。
    /// 盲道黄。视障跑者视图的主按钮底色（文字用黑色）、「最快」标签。
    static let tactileYellowTone = Tone(light: 0xF7BE00, dark: 0xF7BE00)
    /// 陪跑绳橙。回放里两点之间的连线、志愿时长图标底色。
    static let ropeOrangeTone = Tone(light: 0xFF6A13, dark: 0xFF6A13)
    /// 配速三档（快→中→慢），故意避开红绿（HANDOFF §5.1）。列表缩略图的路线用 `paceFast`。
    static let paceFastTone = Tone(light: 0x3558F0, dark: 0x5B7CFA)
    static let paceMidTone = Tone(light: 0x19B3A6, dark: 0x19B3A6)
    static let paceSlowTone = Tone(light: 0xF5B100, dark: 0xF5B100)

    static let runRecordTones: [(name: String, tone: Tone)] = [
        ("tactileYellow", tactileYellowTone),
        ("ropeOrange", ropeOrangeTone),
        ("paceFast", paceFastTone),
        ("paceMid", paceMidTone),
        ("paceSlow", paceSlowTone),
    ]

    static let tactileYellow = dynamic(tactileYellowTone.light, tactileYellowTone.dark)
    static let ropeOrange = dynamic(ropeOrangeTone.light, ropeOrangeTone.dark)
    static let paceFast = dynamic(paceFastTone.light, paceFastTone.dark)
    static let paceMid = dynamic(paceMidTone.light, paceMidTone.dark)
    static let paceSlow = dynamic(paceSlowTone.light, paceSlowTone.dark)

    // 这三个继续用系统语义色：`label` 已经是 21:1，两个背景色本来就是对比的**基准**而非前景。
    static let background = Color(uiColor: .systemBackground)
    static let secondaryBackground = Color(uiColor: .secondarySystemBackground)
    static let textPrimary = Color(uiColor: .label)

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    /// 星火页（设计稿 v2，负责人 2026-11-29 批准）—— **只给星火页用**，不进 `tones`、不当全局语义色。
    /// 2026-09-23 的「固定夜空」例外已撤销：这一页跟随系统明暗，卡片、选中态、字体都和陪跑员首页 v3 同一套。
    ///
    /// 两类取值：
    /// - **字**（卡片里彩色的数字，压在 `Flow.surfaceSubtle` 小格上）：陪跑员橙、跑者蓝各取加深的一档，
    ///   亮暗都要 4.5:1。设计稿原值：亮 `#B45309` 4.64 / `#1D4ED8` 6.20（压 `#F5F6F8`），
    ///   暗 `#FFB25C` 7.81 / `#8CB0FF` 6.48（压 `#2C2C2E`）。「正在同行」那一行的青色复用
    ///   `VolunteerHome.durationTeal`（同值 `#0A6B72` / `#4FC3CC`）。
    ///   检查在 `XinghuoColorContrastTests`。
    /// - **地图图形**（柔光、绳两端的点、光柱）：陪跑员橙、跑者蓝的饱和一档。地图对读屏隐藏、
    ///   同样的数字全在卡片和摘要句里，所以图形不设文字门槛；橙蓝之外还靠形状区分（光团 / 光柱 vs 底座外圈）。
    enum Xinghuo {
        static let volunteerNumberTone = Tone(light: 0xB45309, dark: 0xFFB25C)
        static let runnerNumberTone = Tone(light: 0x1D4ED8, dark: 0x8CB0FF)
        static let ropeTextTone = VolunteerHome.durationTealTone

        static let numberTones: [(name: String, tone: Tone)] = [
            ("volunteerNumber", volunteerNumberTone),
            ("runnerNumber", runnerNumberTone),
            ("ropeText", ropeTextTone),
        ]

        static let volunteerNumber = dynamic(volunteerNumberTone.light, volunteerNumberTone.dark)
        static let runnerNumber = dynamic(runnerNumberTone.light, runnerNumberTone.dark)
        static let ropeText = VolunteerHome.durationTeal

        /// 地图图形色（设计稿 `TH().vol` / `TH().run`）。
        static let volunteerGlowTone = Tone(light: 0xF08A24, dark: 0xFFAA50)
        static let runnerGlowTone = Tone(light: 0x2F6BFF, dark: 0x6EA0FF)
        /// 地图上绳子那根线：亮色藏青、暗色浅灰蓝（设计稿 `#1B2A5C` / `#DDE3F5`）。
        static let ropeLineTone = Tone(light: 0x1B2A5C, dark: 0xDDE3F5)
        /// 你所在的区 / 点中的区或省的描边、「你在 X」：亮色藏青（`Flow.navy`），暗色提亮（藏青压黑底看不见）。
        static let highlightTone = Tone(light: 0x1B2657, dark: 0x8CA5FF)
        /// 卡片上「全部 N 个区 ›」的字：`Flow.navy` 的暗色档压在暗色卡片上看不见，暗色用提亮那一档。
        static let highlight = dynamic(highlightTone.light, highlightTone.dark)
        /// 区名、省名、区里的人数（设计稿 v3 `--lab`）。画在地图层里，对读屏隐藏；字外面描一圈底色（`Flow.surface` / `Flow.page`）。
        static let regionLabelTone = Tone(light: 0x5A3410, dark: 0xF3E6D8)
        /// 没有人的区和省的名字：比 `regionLabelTone` 淡一档，同样描底色。
        static let emptyLabelTone = Tone(light: 0x5B6478, dark: 0xA9B0C0)

        /// 分档色（设计稿 v3 `--t1`…`--t4`，越深人越多）。亮色从浅到深；暗色反过来从暗到亮，最亮那档在黑底上最显眼。
        /// 第 0 档（没有人）用 `emptyTierTone`。
        static let volunteerTierTones = [
            Tone(light: 0xFBE2CA, dark: 0x4A2F17), Tone(light: 0xF6C290, dark: 0x7A4718),
            Tone(light: 0xEC9B50, dark: 0xB8661D), Tone(light: 0xDD7417, dark: 0xF08A24),
        ]
        static let runnerTierTones = [
            Tone(light: 0xDDE6FB, dark: 0x1D2A4D), Tone(light: 0xB6C8F6, dark: 0x2A438C),
            Tone(light: 0x7F9BEC, dark: 0x3F63D1), Tone(light: 0x2B4FD8, dark: 0x6E9BFF),
        ]
        static let emptyTierTone = Tone(light: 0xE3E6EC, dark: 0x2A2D34)
        /// 全国一档中国的底色和省界线（负责人 2026-12-01：照「现状」那张图，暖米色，不要纯灰）。
        /// 有人的省是分档色按 `nationTintShare` 盖在这层底色上混出来的不透明色。
        static let nationLandTone = Tone(light: 0xEFEDE6, dark: 0x2B2924)
        static let nationSeamTone = Tone(light: 0xD5D2C8, dark: 0x47443C)
        /// 分档色占多少、底色占多少：0.55 时四档还分得清，整张图是淡的暖色。
        static let nationTintShare = 0.55

        /// 全国一档某一档的颜色（0 档是底色本身）。
        static func nationTierRGB(_ tier: Int, metric tones: [Tone], isDark: Bool) -> UInt32 {
            let land = isDark ? nationLandTone.dark : nationLandTone.light
            guard tier > 0 else { return land }
            let tint = isDark ? tones[tier - 1].dark : tones[tier - 1].light
            func mix(_ shift: UInt32) -> UInt32 {
                let value = Double((tint >> shift) & 0xFF) * nationTintShare + Double((land >> shift) & 0xFF) * (1 - nationTintShare)
                return UInt32(value.rounded()) << shift
            }
            return mix(16) | mix(8) | mix(0)
        }
        /// 排行条的渐变两端：第 2 档到第 4 档（设计稿 `--barA` → `--vol`）。
        static let volunteerBarStart = dynamic(volunteerTierTones[1].light, volunteerTierTones[1].dark)
        static let volunteerBarEnd = dynamic(volunteerTierTones[3].light, volunteerTierTones[3].dark)
        static let runnerBarStart = dynamic(runnerTierTones[1].light, runnerTierTones[1].dark)
        static let runnerBarEnd = dynamic(runnerTierTones[3].light, runnerTierTones[3].dark)
    }
}

extension UIColor {
    /// `0xRRGGBB` → `UIColor`。只在本文件的调色板里用，不对外做通用工具。
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - App Fonts

enum AppFonts {
    static func largeTitle() -> Font {
        .largeTitle.bold()
    }

    static func title() -> Font {
        .title2.bold()
    }

    static func body() -> Font {
        .body
    }

    static func caption() -> Font {
        .caption
    }

    /// 盲人端表单行（标签 + 输入 + 行内动作）。比正文大一档：64pt 的行里放 17pt 显得空、字显小
    /// （负责人 2026-11-05 看紧急联系人表单：「是不是有点太小了…非常大的空白没有很紧密」，#746）。
    static func formRow() -> Font {
        .title3
    }

    static func primaryButton() -> Font {
        .title3.bold()
    }
}
