# Design Direction

**这份文档回答的是「它该长什么样、为什么」。**
「这页要有什么」在 [`ui-handoff-ios.md`](./ui-handoff-ios.md)，「改完要检查什么」在
[`ui-review-checklist.md`](./ui-review-checklist.md)，三份不重叠。

**怎么用 —— 四步，第二步最容易被跳过：**

1. **出 design plan**：色 / 字 / 布局 / 原则各一句话，色与字直接引用 §2 §3 的既有 token。
2. **对着本文件自审**：「这是不是我对任何同类页面都会产出的默认值？」是就改掉，
   并**说清改了什么、为什么**。确认过才动代码。
3. **写代码**。
4. **截图自评**：跑 `scripts/device-test.sh`（导出的附件在 result bundle 旁的 `attachments/`），
   把图和目标形态并排看。**不要问「好不好看」，要问「差在哪」** —— 官方验证过的句式是：
   > [贴参考图] implement this design. take a screenshot of the result and compare it to the original.
   > **list differences and fix them**

   它的作用是把一个没有判据的审美问题，换成一个有判据的比对任务。

   ⚠️ **看图结论必须注明是哪种构建**：UI 测试构建永远没有高德 key，地图一律降级成占位图，
   截图里的地图区域**不是生产形态**。

> 依据：[`ai-ui-design-workflow-for-swiftui-20260907.md`](../research/ai-ui-design-workflow-for-swiftui-20260907.md) §3.2。
> ⚠️ 那份报告的 **§2.4（Figma）已被 2026-09-21 订正**，见
> [`figma-mcp-bidirectional-20260921.md`](../research/figma-mcp-bidirectional-20260921.md) ——
> 「要 Xcode 27 beta」只对「在 Xcode 里用」成立，Claude Code 直连不受此限，
> 且 `code → design`（把 SwiftUI 推回 Figma）方向现在官方支持。

---

## 1. 方向

| 端 | 性格 | 一句话 |
|---|---|---|
| 盲人端 | **公共服务的克制可靠** | 像市政服务窗口，不像消费级 App。可预期 > 惊喜 |
| 志愿者端 | **运动产品的明快**，但**按场景分档**（见 §6） | 激励与成长可以有节奏感；安全相关一律退回克制 |

**志愿者端的对标是国内跑步 App（Keep / 悦跑圈 / 咕咚）。** 给一个具体产品名比给形容词有用得多 ——
写「明快一点」模型会回到统计默认值，写「像悦跑圈的月度总结那样」它有具体可对齐的东西。

但**只抄三样**：成长曲线的呈现方式、徽章/里程碑的视觉分级、单次服务总结页的信息排布。

⛔ **不抄的三样**（有依据，不是口味问题）：
- **排行榜与相互比较** —— 陪跑不是竞技，把志愿者放进排名会激励「刷单量」而不是「服务质量」；
  且激励体系必须可退出（依据：`live-trip-sharing-and-volunteer-incentives-20260813.md`）。
- **社交流 / 动态广场** —— 会带出盲人用户的行踪与身份，本仓库隐私口径不允许。
- **成就通知抢播** —— Strava 的成就通知不可关闭是已知痛点；我们的通知到达时用户可能正在听订单播报
  （依据：`incentive-ui-blind-first-20260823.md`）。

**盲人端克制的理由不是「反正看不见」** —— `VisionLevel.lowVision`
（[`ProfileModels.swift:406`](../../blindRun/Core/Models/ProfileModels.swift)）是数据模型里的一等公民，
低视力用户**看得见**，只是看不清。视觉层的唯一服务对象就是他们，而他们要的正是克制：
「明快」的典型手段（高饱和强调色、彩色状态点、渐变）与「可读」直接冲突 ——
`AppColors.swift:8-11` 的实测里，`systemOrange` 压白底只有 **2.20:1**、`systemGreen` **2.22:1**，
而正文阈值是 4.5:1。

⚠️ 所以后续每加一个装饰色都要过对比度这一关。**按「反正看不见」那个理由推导，会得出相反的结论。**

---

## 2. Color —— 不新增，直接用 `AppColors`

色板即 [`blindRun/Core/DesignSystem/AppColors.swift`](../../blindRun/Core/DesignSystem/AppColors.swift)，
**本文件不定义第二套取值**（两个源必然漂移）。

> **🔴 裁决（2026-09-08）：两端都跟随系统明暗，盲人端不强制深色。**
>
> 此前三份文档说法不一而代码是第四种：`ui-handoff-ios.md` 写盲人端「深色背景（黑/近黑）」、
> 志愿者端「浅色/标准主题」，`ui-review-checklist.md` 把「深色背景」列为 PR 前必查项，
> 而代码里 `preferredColorScheme` **全仓 0 命中** —— 现状本就是跟随系统。
> 照 checklist 走的人会去实现一个从没存在过的强制深色。**那三处已在本次一并改正。**
>
> 定成跟随系统的理由：**低视力不是单一症状。** 羞明 / 畏光的人需要深色，
> 而视野缺损或对比敏感度下降的人常常需要浅色高亮度。强制任何一种都会把另一半人挡在外面，
> 而系统明暗设置正是用户**已经为自己调好**的那个偏好。`AppColors` 的亮暗两套取值都已验过 ≥4.5:1，
> 两条路都是安全的。

> **~~例外：星火页固定夜空~~ —— 项目负责人 2026-11-29 撤销。** 星火页改为设计稿 v2
> （`docs/ui/mockups/xinghuo-presence-20261129/`）：**跟随系统明暗**，白卡片、藏青选中态、系统字体，
> 和其余页面同一套；不再有夜空、衬线数字、金色按钮、玻璃卡片和闪烁的星星。旧的 `AppColors.Xinghuo` 夜空色板已删。
>
> 仍然保留的星火专用部分（**只给星火页用**，不进 `tones`、不当全局语义色）：
> - 陪跑员橙、跑者蓝。**只用在地图图形上**；卡片里的彩色数字用加深的一档（`AppColors.Xinghuo.volunteerNumber` /
>   `runnerNumber`），「正在同行」那行青字复用 `VolunteerHome.durationTeal`。对比度由 `XinghuoColorContrastTests` 亮暗各算一次。
> - **常驻动效两端都有（已定）**（光团起伏、绳慢慢走、光柱顶端浮动），这是设计稿 v2 右侧「动效」表的内容。
>   盲人端也保留，负责人 2026-11-29 原话：「盲人也触发动效吧」。
>   它与 §7「盲人端无非用户触发动效」冲突，按 §6「激励」档处理：只在页面看得见、App 在前台、「减弱动态效果」关闭时走，
>   打开时全部静止、范围之间只淡入淡出。**这一条不外推**到盲人端其他页面。

> **例外：陪跑员首页底部「接单中」胶囊的浅绿底深绿字（项目负责人 2026-11-04 定稿，#694）。**
>
> 陪跑员首页 v3 把底部入口从饱和绿色通栏（`availabilityOnSurface` 白字）换成白色底座里的一枚胶囊，
> 接单中是浅绿底深绿字。取值照样例 `docs/ui/mockups/volunteer-home-v3-20261104/home-v3.html`：
> 亮色 `#E3F2E7` / `#155E2C`（6.79:1），暗色沿用接单页胶囊那一对 `#10381F` / `#7BD99E`（7.63:1）。
> 放在 `AppColors.availabilityPillSurface` / `availabilityPillText`，**只给这枚胶囊用**，不进 `tones`、不当全局语义色。
> 对比度由 `LowVisionChannelTests.testAvailabilityPillTextReadableOnItsSurface` 亮暗各算一次。
> 理由：「我现在在不在接单」是首页底部唯一的常驻状态，绿色是它已经用了两个月的线索；
> 浅底深字让它不再压住内容，又不丢这条线索。首页其余卡片的图标色仍只用 5 个语义色。

> **例外：陪跑员首页的三种卡名色与页顶天蓝渐变（项目负责人 2026-11-04 看真机截图后要求，#694）。**
>
> 原话要点：陪伴时长要天青色，不是绿色；连续陪跑和评分两张卡要两种颜色；页顶要有天蓝渐变。
> 取值照样例 `home-v3.html`：天青 `#0A6B72`、橙 `#C2410C`、琥珀 `#9A5B00`，暗色档 `#4FC3CC` / `#FF8A4C` / `#F0B54A`；
> 渐变 `#CFE3F7` → `#E7EEF6` → 页面底色（暗色 `#0F2033` → `#0A121C` → 黑）。
> 放在 `AppColors.VolunteerHome`，**只给首页卡片用**，不进 `tones`、不当全局语义色。
> 卡名色是字，压白卡与 `#1C1C1E` 卡都要 4.5:1，由 `VolunteerHomeColorContrastTests` 钉住（含验红：亮色值压暗卡必须不达标）。
> 颜色只是冗余线索：每张卡左上角都有卡名和图标。
>
> **同一组再加一色：里程靛蓝 `#3D4FB8` / 暗色 `#8C9BFF`（负责人 2026-11-05 批准跑步数据页 v1，#710）。**
> 只给「连续陪跑」跑步数据页的里程卡与提要用，进 `VolunteerHome.cardTitleTones`，同一组对比度用例覆盖。
> 陪跑日历的五档深浅（`VolunteerHome.calendarLevelTones`）只当图形，不承载唯一信息（卡上有陪跑天数，读屏与 AX3 列表给每月天数），
> 用例只钉「逐档单调、最深一档过 3:1」。

> **例外：同一组四色 + `success` 扩到跑步记录两端（负责人 2026-11-07 批准「数字照健身上色」，#823）。**
> 跑步记录列表的汇总卡、两端跑后详情的指标格与单段表，数字照苹果「健身」上色：时间琥珀、距离靛蓝、配速天青、步数与步频橙、爬升绿。
> **不新增取值**：`AppColors.RunRecordMetric` 只是 `VolunteerHome` 四色与 `success` 的别名，只给跑步记录用，不进 `tones`。
> 数字是字，压白卡 / `#1C1C1E` 卡都要 4.5:1，由 `RunRecordMetricColorContrastTests` 钉住（含验红，并钉「只许是已批准取值」）。
> 颜色只是冗余线索：每个数字上面都有灰色标签，读屏念标签加数值。详情顶部的高德底图同时降饱和（路线下垫半透明面，见 `run-record/DECISIONS.md` 2026-11-07）。

> **例外：按钮专用的底色、字色与描边（项目负责人 2026-11-05 定稿，#749）。**
>
> 放在 `AppColors.ButtonPalette`，**只给按钮用**，不进 `tones`。暗色主按钮底 `#0A6FE0`（白字 4.81:1，不再靠「20pt 粗体算大字」）；
> 次按钮浅蓝底 `#E0EBF8` / `#0B2440` + 字与描边 `#0058C7` / `#409CFF`（暗色 `#409CFF` 是系统蓝在「增强对比度」下的取值）；
> 灰按钮 `#E9E9EE` / `#3A3A3C` + 描边 `#7C7C80` / `#6E6E73`；按下态各自加深一档（原来整块变透明，白字掉到 3.91:1）。
> 全是不透明色，对比度由 `PrimaryButtonContrastTests` 逐对、亮暗各算，含控件边界 3:1。依据：`docs/research/primary-button-restyle-20261105.md`。

> **例外：陪跑员订单页 v2 的状态色（V13）** —— 规则与已落地的色见下方偏离表「§2 / §5 不新增强调色」那一行，这里不留第二份。
>
> **例外：盲人订单页头卡也用同一套状态色（项目负责人 2026-10-07 拍板，推翻 10-06「盲人端头卡用浅色」）。**
> 方向 A「同一根绳」（`docs/ui/mockups/blind-redesign-20261007/final/`，OpenSpec `redesign-blind-runner-screens-a`）：
> 约好藏青、出发蓝、汇合与倒计时琥珀、跑步中青绿、已完成绿；匹配中还没有陪跑员，仍是白卡。
> **没有新增任何颜色**，取值与对比度断言全部复用陪跑员端（`FlowDesignSystemTests` 逐色验 `onHero*`）。
> 理由：低视力用户扫一眼头卡颜色就知道走到哪一步，与陪跑员端是同一个产品；颜色只是冗余线索，
> 每一步的状态仍由头卡那句话与引导绳读屏标签承担。
> 跑步中只补了一个：`AppColors.Flow.statePaused`（跑步页暂停时的头卡底色，与其他状态色同一套半透明白字，对比度用例
> `FlowDesignSystemTests.testHeroCardTextClearsTheBodyThresholdOnEveryStateColour` 逐色覆盖）。节奏卡**不用**状态色
> （它不是头卡）：圆点用 `accent` / `blueTint`，信号卡的黄复用 `cta` / `ctaStroke`。
>
> **同一套状态色也用在锁屏实时活动卡上**（项目负责人 2026-09-26 拍板），页面底、其他卡片、按钮仍不随状态变色。
> 锁屏卡那一份在 `blindRunWidget/Shared/GuideRunActivityShared.swift` 的 `LiveActivityStatePalette`
> （widget target 编译不到 `AppColors`），取暗色档（锁屏上永远深色呈现），与 app 侧同名色同值，
> `GuideRunActivityTests.testStatePaletteMatchesTheFlowPaletteDarkTones` 逐项对撞。
> ⚠️ 交付包说 `onHero*` 在所有状态色上都 ≥4.5:1，**实测不成立**：小标题白 80% 在出发蓝上 4.36:1、
> 汇合琥珀上 4.45:1，`gold` 在出发蓝上 4.32:1，所以 app 与锁屏都改成小标题 90% / 副文 94%，
> 金色只留给 32pt 的大字（`GuideRunActivityContrastTests` 钉住锁屏小字 ≥4.5:1）。

> **例外：两端「跑步中 / 跑完了」页自己的一组颜色（项目负责人 2026-12-01 定稿）。**
> 这两屏改成整屏一种底色、数字直接压在页底上（`docs/ui/mockups/run-screen-fullbleed-20261201/`）。
> 取值在 `RunScreenPalette`（`blindRun/Shared/RunScreenStyle.swift`），亮暗各一套、跟随系统，**只给这两屏用**，不进 `tones`。
> 强调色沿用已批准的取值：跑步中青 `#0A6B72` / `#4FC3CC`（同 `VolunteerHome.durationTeal`），跑完了绿。
> 字直接压在页底上，对比度由 `RunScreenColorContrastTests` 亮暗各算一次（含圆键描边 3:1 与验红）。

- 语义色 5 个：`primary` / `destructive` / `warning` / `success` / `textSecondary`，各带亮暗两套。
- 亮色模式**不用 iOS 系统语义色**（上面那组实测数字就是理由），暗色模式用系统色。
- 改任何取值先跑 **`LowVisionChannelTests`** —— `testEverySemanticColorClearsTheBodyTextContrastThreshold…`
  按 WCAG 相对亮度公式在亮暗两套外观上重算，`testTheContrastFormulaActuallyRejectsTheOldSystemColors`
  反过来验证这套公式真的会拒（防止断言恒真）。
  ⚠️ `AppColors.swift:17` 的注释此前写的是 `AppColorContrastTests`，**全仓不存在这个类型**，
  照它去跑只会「找不到就跳过」—— 已在本次一并改正。
- 系统「增强对比度」开关打开时，`HighContrastText` 会把次要色并到 `textPrimary`（换 AAA 的 7:1），
  **不要另起一套增强色板**。

**新增强调色的门槛**：先证明现有 5 个语义色都表达不了这个含义，再跑对比度，再改。
装饰性色彩（纯为了好看的）**一律不加**。

⚠️ **两项本仓库目前没有覆盖的对比度要求**（还没有测试在守，改动时人工过一遍）：

- **有意义的图标与控件边界需要 ≥3:1**。`LowVisionChannelTests` 验的是**正文文本**的 4.5:1，
  图标、分隔线、输入框边框、按钮描边**都不在它的断言里**。纯装饰性图标不受此限，
  但「用来区分状态的图标」是有意义的图标。
- **按下 / 聚焦 / 禁用态在亮暗两套外观下都要同样可区分**。
  一个在亮色下明显的按下态，换到暗色下常常就看不出来了 —— 两套要分别看。

来源：`ui-ux-pro-max` 的 `references/pro-rules.md`（MIT）。**那个 skill 的其余部分不采用**
（它要求 44pt 触达，我们盲人端要 64pt，整体标准低于本仓库），只取这两条我们确实缺的。

---

## 3. Type —— 用 `AppFonts`，且永不封顶

- 5 个语义函数：`largeTitle` / `title` / `body` / `caption` / `primaryButton`
  —— 在 `enum AppFonts`，与 `AppColors` 同文件（`AppColors.swift:94-114`）。
- **不封顶 Dynamic Type**。AX4 / AX5 正是低视力用户实际会设的档位（body 在 AX5 是 53pt ≈ 默认的 310%），
  封在 AX3 等于把最后两级从目标用户手里拿走。理由与实测见
  [`dynamic-type-scale-20260812.md`](../research/dynamic-type-scale-20260812.md)。
- **最大字号（AX5）只在盲人端测**（负责人 2026-11-05 定）。陪跑员视力正常，陪跑员端的审计与截图用例只跑默认字号的亮 / 暗两遍，
  `appearanceVariants` 不取 `ax5-*`，也不为 AX5 改陪跑员页的布局。审计里的 `.dynamicType`（字能否跟着系统放大）照常开。
  两端共用的页面（登录、选角色）按盲人端处理。这条只管**测什么**：代码里照样不封顶。
- **不用 `.font(.caption2)`**，`.caption` 也要谨慎（`swiftui-pro/references/design.md:32`）。
- 正文列宽上限 `BlindLayout.readableContentWidth = 700`（每行 45–75 字符）—— 放大字号后横扫整行会串行。

---

## 4. Layout

六条可对着像素核对的规则在
[`blind-ui-visual-benchmark-20260808.md`](../research/blind-ui-visual-benchmark-20260808.md) §1，
**本文件不复述**。只记它们的共同前提：

> **一屏一个主任务，主动作是一整块面积而不是一个「按钮」。**

配套的既有实现（用它们，不要重写）：
- `PrimaryButton`：实心胶囊（#749，负责人 2026-11-05 定稿）。看得见的胶囊 52pt 高、左右各收 12pt，
  **可点区仍整行 ≥64pt**（样式里的透明边距，尺寸在 `AppButtonMetrics`）；大字号时胶囊随文字长高，圆角封顶 26。
  成套：次按钮 `OutlineSecondaryButtonStyle`（浅蓝底 + 细描边）、灰按钮 `NeutralButtonStyle` / `secondaryFillButtonLabel`
  （上一步、关闭）、文字按钮 `TextButtonStyle`（不变）。并排的一行挂 `.capsuleButtonsInRow()`（只变矮不收窄）。
  同一屏只留一个实心主按钮。
- **订单流程主按钮两端统一藏青**（负责人 2026-11-12 批准，#971，原话「藏青，开始改」）：约跑页起、两端订单页、
  通话确认页、陪跑员邀请卡与订单相关弹层的主按钮都是藏青 `AppColors.Flow.navy` 底白字 ——
  订单页用 `BlindOrderStageButton(.solid)`（胶囊，`OrderFlowBottomActions` 默认就走它），约跑页用
  `PrimaryButton(tone: .navy)`，其余 `FlowActionButton(.primary / .raisedPrimary)` 也是藏青（圆角 17，形状未改）。
  **不再有黄色主按钮**。设置、资料、登录等表单页仍用亮蓝 `PrimaryButton`（默认 `tone: .accent`）。
  约跑页整页强调色同为藏青：选中的日期 / 时段是藏青实心白字，没选中的保持灰描边。
- **订单页返回键两端都是圆形 ‹**（44pt 圆、64pt 可点；深色头上是深色半透明圆底），不再有「‹ 订单」「‹ 返回」文字键。
- **按钮上称呼对方用角色**：「打电话给陪跑员 / 打电话给跑者」，动词一律「打电话」，不用「致电」；
  页头标题用姓（「陈正在来找你」），人物卡显示「陈*」。
- `BlindLayout.compactDecorativeMapHeight = 96`：矮窗口（iPhone 横屏）下装饰地图的高度上限。
- 次级操作**整行铺满竖直堆叠，绝不并排** —— 对标的同类产品里**没有一个**把次级操作并排放。
- 圆形大按钮是错方向：同外接尺寸下圆形只有 π/4 ≈ 78.5% 的可点面积。
- **按最坏条件设计，不按办公室条件设计。** 这是一个**户外跑步**App：
  大太阳下的屏幕、单手操作（另一只手牵引绳或导盲杖）、跑动中的抖动、手套、汗手、弱网、低电量。
  阳光下可读性对低视力用户是核心场景而不是边缘情况 —— 它把有效对比度直接拉低一个档，
  这也是 §2 那条「不加装饰性色彩」的另一半理由。
- **固定在屏幕边缘的东西必须尊重 safe area，且不要挂在 `NavigationStack` 外层。**
  `safeAreaInset` 穿不过 UIKit 承载的导航容器，外层底栏会盖住二级页自己的底栏。
  2026-10-30 真机量到「个人资料」的「保存」被常驻红条盖住 56/64pt（#605），`isHittable` 仍报 true。

---

## 5. Principles

1. **视觉语言全 App 统一且克制**，色板即 `AppColors`，不新增强调色（唯一例外：陪跑员订单页 v2 的头卡状态色，见 §6.1）。
2. **两端差异只走三个轴：信息密度、层级丰富度、文案语气。** 不走两套色、不分叉共享组件。
3. **盲人端的「温度」由播报措辞与触觉反馈承载，不由颜色承载。**
   这条已有测试钉住而不只是主张：`LowVisionChannelTests.testEveryOrderStatusMakesAnExplicitHapticDecision`
   要求每个订单状态都**显式**决定用哪种触感（不许漏），
   `testProgressAndSetbackDoNotShareTheSameHaptic` 要求「进展」与「挫折」触感可区分 ——
   加新状态时编译器与测试会逼你做这个决定。
4. **安全相关界面在两端都用最克制的一档**，且与激励类界面在视觉上明确可区分。

> 第 2 条的代价说明：两端做两套视觉语言，意味着 `AppColors` 与
> `HighContrastText`、`PrimaryButton`、`BlindLayout`（含 `.readableContentColumn()` 修饰符，
> 定义在 `ReadableContentColumn.swift` —— 那是**文件名不是类型名**）这三处共享实现要分叉 ——
> 它们是目前最值钱的设计资产，每一条注释里都压着一次实测。分叉的收益是「看起来不一样」，
> 代价是每条无障碍保证都要维护两遍。**不划算。**

---

## 6. 场景分档（志愿者端尤其重要）

| 场景 | 档位 | 具体表现 |
|---|---|---|
| 激励 / 成长 / 徽章 / 历史轨迹 | **明快** | 信息密度可高、层级可丰富、可有进度动效 |
| 派单 / 接单 / 通话磨合 | 中性 | 按 `ui-handoff-ios.md` 的页面规格 |
| **服务进行中 / SOS / 位置上报 / 距离预警** | **最克制** | 一个身份 + 一个巨大动作，无装饰、无非用户触发动效 |

**运动产品的语言用在 SOS 界面上是灾难** —— 那一屏的目标是「按下去不出错」，不是「让人有成就感」。
SOS 二次确认文案是逐字锁定的（`AGENTS.md` §6），那种严肃度与「今天又解锁一枚徽章」
放进同一套视觉语言里会互相削弱。

### 6.1 例外：陪跑员订单页 v2（项目负责人 2026-09-26 拍板）

交付包 `zhumangpao-handoff/`（00–07）与本文件有冲突，下面六条**只对陪跑员订单页生效**（`VolunteerOrderFlowPage`
及其组件 `FlowV2Components.swift` / `RopeView`），盲人端与其余页面照旧。OpenSpec 变更 `restyle-volunteer-order-page-v2`。

| 本文件的规则 | 陪跑员订单页 v2 的做法 | 为什么接受 |
|---|---|---|
| §3 永不封顶 Dynamic Type | **只有主角数字**（`flowHeroNumber`）封顶 AX2（约 1.4 倍），其余文字照常不封顶。**跑步中页不在例外内**（`capped: false`，#218）：那一屏的数字就是全部内容，《跑步中与跑后》要求不封顶，宽度靠 `minimumScaleFactor` 兜；封顶的数字被真机审计判「改不了字号」 | 80pt 的数字在 AX5 下放大三倍会把整张头卡撑出屏幕；这个数字同时写在副文和读屏标签里，封顶不损失信息 |
| §6 服务进行中「无非用户触发动效」 | 出发中头像光晕、在场圆点的呼吸保留；「减弱动态效果」打开、App 不在前台、视图不可见时静止（`FlowLoopingPulse`） | 陪跑员端出发 / 汇合阶段主要靠扫一眼判断「还在更新吗」，循环动效是活着的信号；跑者端不受影响 |
| §4 次级操作绝不并排 | 快捷回复、汇合页「打电话 / 找不到对方」默认两列，AX 字号下改竖排 | 陪跑员单手骑车 / 小跑，两个并列的对等选项比竖排少一次视线移动 |
| 色板只用 `AppColors` | 并进 `AppColors.Flow`（没有另起 `ZColor`），navy / page / 文字取值随交付包微调，盲人端首页一起变 | 同一个产品方向，不是第二套色板；每个新色都进了 `FlowDesignSystemTests` 的配对断言 |
| 触达 64pt | 主按钮、次要按钮（含响铃、快捷回复）仍 64；两列按钮 48、文字按钮与求助胶囊 44 | 陪跑员是明眼人，44 是 Apple HIG 下限；最常按的那几枚仍守 64。断言在 `testVolunteerOrderV2AuxiliaryTargetsKeepTheFortyFourFloor` |
| §2 / §5 不新增强调色 | **头卡按订单状态着色**：约好 / 跑者取消藏青、出发主蓝、汇合琥珀、完成绿（`AppColors.Flow.state*`，v2 C01）。**跑步中页头卡是青绿 `stateRunning`（`#0A6B72`），暂停时换暂停灰 `statePaused`**（`VolunteerRunningPage`，暂停灰由 FE-3 加；青绿由负责人 2026-09-30 启用，`DECISIONS-v2.md` V19，覆盖 #227 当初为避免新增色而选的藏青）；锁屏卡在 widget 目标里另有一份同值色板（FE-2）。状态色**只出现在头卡**，例外只有汇合页方位盘、响铃按钮、④b「打电话」；唯一主按钮原是黄色，2026-11-12 起改藏青（#971，见 §4），红色只给求助（C06） | 项目负责人 2026-09-26 拍板（`DECISIONS-v2.md` V13）：陪跑员骑车 / 小跑时扫一眼头卡颜色就知道这一单走到哪了，这是信息不是装饰。头卡上的字全是半透明白，逐色验 ≥4.5:1 在 `testHeroCardTextClearsTheBodyThresholdOnEveryStateColour`（交付包原值算不过，已调，见 `FlowPalette` 第 6 条） |

⚠️ **这六条不许外溢**。盲人端照抄其中任何一条都是回退 —— 那边的约束来自视障用户本身，不是审美。
**唯一已批准的外溢是最后一行的头卡状态色**（负责人 2026-10-07，见 §2 例外段）；其余五条对盲人端仍然无效，
尤其是封顶 Dynamic Type、44pt 触达与次级操作并排。

---

## 7. 反指纹清单（iOS 版，逐条点名）

外面流传的那份 AI 指纹清单（Inter / Roboto、紫色渐变、玻璃拟态）是 **Web 语境，对本仓库无效**：
iOS 默认排版是 San Francisco；玻璃拟态在 iOS 26 是 Apple 官方方向，与 Web 的结论相反。
以下是本仓库自己的清单 —— **写「好看一点」没用，要逐条点名**（依据：调研报告 §3.3 的 B 派论据）。

- ❌ 清一色 `.blue` 做强调色（SwiftUI 默认值，等于没做选择）
- ❌ 所有卡片同一个 `cornerRadius` 而无视层级差异
- ❌ 用 SF Symbols 堆装饰 —— 每个图标要么有 `accessibilityLabel`，要么 `accessibilityHidden(true)`
- ❌ `.font(.caption2)`；`.caption` 承载正文
- ❌ 盲人端的非用户触发动效（页面出现时的淡入上滑、常驻的呼吸/闪烁状态点）
- ❌ 用颜色作为唯一的状态区分手段（色觉障碍 + VoiceOver 都拿不到）
- ❌ 把「订单进行中」这类状态做成彩色圆点 + 小字，而不是一句可播报的话
- ❌ 三列指标网格塞进窄屏（AX5 档必然截断 —— 已有实测：志愿者端指标格截断成「…」）
- ❌ 为了「看起来饱满」增加的说明性小字（每多一行，VoiceOver 用户就多划一次）
- ❌ **用 emoji 当图标**。VoiceOver 会把 emoji 按 Unicode 名念出来（🎉 念成「派对拉炮」），
  在状态播报里就是一句噪音；它还不随 Dynamic Type 缩放、不跟随明暗模式。
- ❌ **只做 happy path**。每个界面要交代完整状态集：加载中 / 空 / 错误 / 禁用 / 离线。
  这是 AI 生成界面最稳定的缺口 —— 好看的那张图永远是数据齐全的那一张，
  而盲人端「点了没反应」就是事故（`AGENTS.md` §1）。

---

## 8. 写作原则

界面里的字是设计内容，不是装饰。以下五条取自 Anthropic `frontend-design` skill 的
`## More on writing in design`，**对本仓库比它的视觉部分更重要** —— 盲人端的「界面」相当程度上就是
文案与 TTS 播报。

1. **按用户理解的方式命名**，不按系统实现命名。用户管理的是「紧急联系人」，不是 `EmergencyContactResponse`。
2. **动词用主动语态，按钮说清按下去会发生什么**：「确认下单」而不是「提交」。
3. **一个动作在整个流程里保持同名** —— 按钮叫「确认出发」，后续播报就说「已确认出发」。
   这一条对 TTS 尤其硬：用户听到的词和他按的词不一致时，无法确认操作是否生效。
4. **错误不道歉，也绝不含糊**：说清发生了什么、怎么办。不写「哎呀，出错了」。
5. **空状态是行动邀请**，不是情绪表达。

### 两端语气对照

「文案语气」是 §5 三个轴里最容易停在形容词上的一个，所以给具体例子。
**两端真正的差异不是「活泼 vs 严肃」，而是「这句话要不要能脱离屏幕独立成立」** ——
盲人端的每一句都会被念出来，听的人没有视觉上下文可参照；志愿者端可以依赖屏幕上正在显示的东西。

| 时刻 | 盲人端（克制可靠，句子自足） | 志愿者端（明快，可依赖上下文） |
|---|---|---|
| 服务完成 | 「本次陪跑已完成，用时 42 分钟，5.2 公里。」 | 「完成！5.2 公里，比上次多 800 米」 |
| 志愿者接单 | 「张师傅已接单，预计 10 分钟后到达出发点。」 | 「接单成功，10 分钟后见」 |
| 空状态 | 「当前没有进行中的订单。双击下方按钮开始预约。」 | 「今天还没有服务记录」 |

左列每句都能在**完全没有屏幕**的情况下听懂并知道下一步；右列可以省略主语和指引，
因为用户正看着那块屏幕。**这条差异比语气词重要得多。**

**本仓库叠加的红线**（`AGENTS.md` §6，违反是事故不是风格问题）：
- 永远不得宣称短信已发出 / 已送达 / 家属已被通知；
- SOS 降级为本地拨号时，必须说清「App 不会代你发送求助」；
- 状态词必须与 `AGENTS.md` §5 的状态机一致，不得自造同义词。

---

## 9. 视觉参考素材（注意：不在仓库里）

`docs/ui/reference-screenshots/`（12 个同类产品的截图）被 [`.gitignore:81`](../../.gitignore) 显式忽略，
**从未提交过任何分支** —— 它只存在于最初做竞品调研那台机器的工作区。

⇒ 「从 reference-screenshots 挑一张贴进 prompt」**不能作为团队流程**写进来，别人 clone 下来没有这批图。
可复用的锚定物只有两个，都在仓库里：
- [`blind-ui-visual-benchmark-20260808.md`](../research/blind-ui-visual-benchmark-20260808.md) 的六条规则（文字形式，人人可读）；
- `docs/ui/legacy-screenshots/`（已提交，23 个文件），但它是**旧 Flutter 版**，
  按 `ui-reference-audit.md` §6 的裁决使用 —— 那里逐条写了哪些不适合新版。

**决定（2026-09-08）：保持忽略，不提交进仓库。** 理由是第三方 App 截图进版本库的使用边界不清晰，
且会给仓库增加约 112 个二进制文件。⇒ **本文件与任何团队流程都不假设有人手上有这批图**，
视觉锚定一律走上面那两个文字/已提交的来源。
