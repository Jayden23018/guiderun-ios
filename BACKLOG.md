# BACKLOG

## 待真机补测

合并时没跑真机的改动记在这里。负责人以后统一跑。跑过就删掉那一条，把结果写到对应 PR 的评论里。

### 视力状况同意文案按「向第三方提供」重写、CG-6 改回「牵引方式偏好」、星火页陪跑员格子 3 公里（2026-12-03，backend#1094 #1101）

只跑了编译门禁（`xcodebuild build-for-testing` 通过）。真机当时锁屏，`scripts/device-test.sh` 在探活处失败，一条用例也没跑。

- [ ] 单测 suite：`PrivacyConsentTests`、`DispatchAlgorithmNoticeTests`、`XinghuoSnapshotTests`。`PrivacyConsentTests.testDisclosureFingerprintIsPinnedToItsVersion` 在 main 上本来就是红的（#1074 把「牵引绳」改成「陪跑绳」没更新视力那行指纹），这次一并改成新指纹，Mac 上用同一算法重算过 appLaunch、volunteerIdentity、blindVisionProfile、voiceOrderThirdPartyLLM 四行都对得上。
- [ ] 截图回帖到 backend#1094：①「我的」→ 个人资料 → 视力状况与导盲犬卡的同意页（上、下两屏）；② 订单匹配中 → 取消匹配 → 匹配规则说明页的「哪些信息不参与排序」一节。
- [ ] 星火页附近一档在真机上看：陪跑员格子 0 位时标题念「X 公里内陪跑员还不多」；有陪跑员时「在你 X 方向」与「就在你身边」的临界是约 2.1 公里。

### 星火页 v3 真机四个问题：全国只要中国、所有区都画、可见区域居中、可拖可缩放（2026-11-30，backend#378）

只跑了编译门禁和 Mac 上的纯逻辑检查（真实源码 + XCTest 垫片），没跑真机。

- [ ] 单测 suite：`XinghuoCameraTests`（新）、`XinghuoLayoutAndStateTests`、`XinghuoChoroplethTests`、`XinghuoSnapshotTests`。`XinghuoLayoutAndStateTests.testNoLocationOnlyBlocksNearby` 在 Mac 上是红的（v3 起全国卡片不再有大数字，用例还按 v2 断言 1204），不是这次改的。
- [ ] 真 key 构建：本市所有区都有轮廓，没人的区灰色只写名字；卡片写「深圳 · 9 个区里 N 个有陪跑员」。
- [ ] 真 key 构建：打开本市，你所在的区（深色描边那一块）在标题和卡片之间那块的正中，约占一半，四周是邻区；区名和人数不写到标题、范围切换底下；图例那一行垫着底色读得出。换到龙岗北片、盐田这类位置各看一次（负责人 2026-11-30 改定：进这一页时把自己所在的区放在最中间，不再以「你」的坐标为中心装下全城）。没开定位时整座城市居中放满。
- [ ] 真 key 构建：本市、全国单指拖、双指捏：色块、区名人数、省名、「你」的点贴着地图，没有明显滞后或错位；拖不出城市 / 中国太远；缩放有上下限；拖动不会选中区（特别试「拖一小段、很快抬手」）；点「全部 9 个区 ›」展开卡片时没拖过的地图不跳；区界还没查完就拖一下，查完后镜头换成查完后的初始画面（你所在的区居中）。
- [ ] 拖过之后右下出现「回到原位」：点了飞回；开「减弱动态效果」时直接跳回；盲人端能点高度 64pt，旁白念得到。换范围、换陪跑员 / 跑者后回到初始画面。
- [ ] 全国（负责人 2026-11-30 改定）：铺高德标准地图，中国以外被页面底色遮住（看有没有漏出邻国的地或地名、蒙版有没有把中国整块盖住或缺角）；有人的省盖半透明颜色，四档分得清，底下的地名还读得出；没人的省不盖颜色；地图上不再有我们自己写的省名。
- [ ] 本市、全国拖动和双指缩放：色块和底图是一体的，不再相对滑动（色块现在是高德自己的多边形）。区名、人数和「你」的点仍是盖在上面的一层，看它们跟不跟手。
- [ ] 全国第一次打开：先出地图和蒙版，有人的省先上色；杀掉 App 再进，应立刻出来（每个省单独存档）。`xinghuo-boundary` 日志里 `extent 100000` 一行的段数记下来（段数很多时蒙版可能画错）。
- [ ] 切范围：切走的那张地图淡出后拆掉，切回来重新建，看有没有白屏一下或明显卡顿。
- [ ] 「控制台」按 `xinghuo-boundary` 过滤，记下 `extent 100000`、`extent 460000`、`extent 710000` 三行（段数、最南最北纬度）：南海诸岛（最南约北纬 3.8°）、台湾有没有边界，报给负责人拍板。日志里有 `failed` 或 `no polylines` 行也一并记下。

### 星火页 v3：本市 / 全国改成区、省分档上色，去掉光柱（2026-11-30，backend#378）

只跑了编译门禁和 Mac 上的纯逻辑检查，没跑真机。上面 v2 那一节里「本市 / 全国在卡片上逐项念、轻点两下切换、回到全市」已经不适用：现在排行每一行是一个读屏元素，没有卡片「操作」了。

- [ ] 单测 suite：`XinghuoChoroplethTests`（新）、`XinghuoSnapshotTests`、`XinghuoLayoutAndStateTests`。
- [ ] 真 key 构建：本市的区界、全国的省界和高德底图对齐（亮 / 暗）；你所在的区描藏青边，「你」的点落在自己所在位置。
- [ ] 真 key 构建：全国那一档省界查得到。高德 iOS 文档写 `polylines`「仅支持区县级别」；查不到时全国一档不上色，要负责人定怎么办（不许换数据源）。
- [ ] 真 key 构建：「控制台」按 `xinghuo-boundary` 过滤，记下查一个市、查全国各一次的那一行（查询次数、秒数、抽稀前后点数），写进 PR #1051。第二次进页面应读存档、不再查。
- [ ] 真 key 构建：北京（直辖市多一层「北京城区」）和东莞（下面直接是街道）能上色。
- [ ] 点右上角「跑者」：地图、图例、排行换成蓝色，各区依次重新上色；开「减弱动态效果」时全部静止。
- [ ] 旁白：摘要句第一个念，然后两个胶囊、三个范围按钮；排行每一行能逐个听（「第 1 名，南山区，22 位陪跑员，跑者 6 位，你在这里」）。
- [ ] 点卡片右下角「全部 9 个区 ›」：卡片里列出全部有人的区，「你」那一行有标记，再点「收起」；全国同样。盲人端这个按钮能点的高度 64pt；旁白逐行念完整排行；最大字号下卡片能滚到底。
- [ ] `AccessibilityAuditTests` 三条星火用例重跑（v2 那两条 `Contrast failed` 还没修，这次没碰）。

### 星火页 v2：真实接口、三个范围、跟随明暗（2026-11-29，backend#378）

2026-11-30 在 iPhone 16 Pro 上补跑了一部分（`2b9b133b`），结果在 backend#378 的 2026-11-30 评论。勾掉的是跑过且通过的。

- [x] 单测 suite：`XinghuoSnapshotTests` 15、`XinghuoLayoutAndStateTests` 13、`XinghuoColorContrastTests` 4，全部通过。
- [ ] 单测 suite：`LowVisionChannelTests`（这次范围外，没跑）。
- [ ] `AccessibilityAuditTests.testBlindXinghuoPageShowsSummaryAndPassesAudit`（亮 / 暗 / AX5 亮 / AX5 暗）：跑了，失败，`Contrast failed`；AX5 全国那一档布局重叠。等负责人定怎么改。
- [ ] `AccessibilityAuditTests.testVolunteerXinghuoPageShowsSummaryAndPassesAudit`：跑了，失败，`Contrast failed`。
- [x] `AccessibilityAuditTests.testXinghuoFailureShowsReloadWithoutNumbers`：通过（手机亮色）。
- [ ] `ScreenTourTests.testTour_B30_Xinghuo`（这次范围外，没跑）。
- [x] 真 key 构建目视：附近那一档柔光、绳、3 公里圈和高德底图对齐（亮 / 暗都看了）。
- [ ] 真 key 构建目视：10 公里那一档（附近陪跑员不足 3 位时才出现，这次是 3 公里，没看到）。
- [x] 旁白：摘要句第一个念；本市 / 全国在卡片上逐项念名字和人数，轻点两下切换，末尾有「回到全市」/「回到全国」。
- [x] 减弱动态效果：三个范围全部静止。
- [x] 其他地图没被带坏：约跑页选点、订单页地图正常。
- [ ] 其他地图没被带坏：另一端的订单页、轨迹回放、跑步记录（没看）。

### 约跑页：定位没回来时不再用演示坐标下单（2026-11-27）

负责人 2026-11-27 定：本次直接合并，不跑真机。7 个单测 suite 已在 2026-11-27 晚补跑（iPhone 16 Pro，`145033be`，passed=83 failed=0），复现用例没看过它先失败。下面两条手动步骤还没做。

- [ ] 手动（演示云端，不是 Mock），定位没到：趁定位还没回来时进约跑页（例如刚授权那一下；系统可能直接给缓存位置，复现不出就跳过）。出发点应显示「还没拿到当前位置」。点「开始找陪跑员」应转圈最多 5 秒，仍没有定位时提示「还没拿到当前位置，请稍等再点，或选常用地点。」。定位回来后红字消失。
- [ ] 手动，临时精确位置：系统设置里关掉本 App 的「精确位置」，进约跑页，点「开始找陪跑员」，系统框选「允许一次」。应直接下单成功，出发点是当前位置，不用点第二次。

### 约跑页「目前附近无志愿者」提示卡（Jayden23018/guiderun-ios#1047，2026-11-27 合并）

- [ ] 打开 VoiceOver 用耳朵听一遍焦点顺序和结果通告，然后归档 OpenSpec `add-nearby-volunteers-notice`（任务 2.3）。
- [ ] 连真实后端联调一次（需要后端新端点已部署）。

## 暂不做 / 待排期

负责人定了这次不做、或要等数据和排期的事。要做时从这里开 issue。

### 跑后记录读屏：路线叙述与途中记录的剩余 P1（Jayden23018/blind-run-ios#580，2026-11-30 收口）

- [ ] 路线叙述的走向、地标、坡度。要逆地理编码和海拔分段数据，现有数据不够。
- [ ] 途中记录的措辞和休息地名 `placeName`。
- 已定不做：分段备注。负责人 2026-10-28 选 A（不做）。

### 两端二级页设计语言不统一（Jayden23018/blind-run-ios#947，2026-11-30 收口）

- [ ] 盲人端用 `GroupedCardStyle` / `SettingsTile`，陪跑员端用 `VolunteerSecondaryStyle` / `VolunteerAccountPagesStyle`，两套写法并存。负责人 2026-11-11 定这次不做。待排期：逐页截图两端的二级页，出一份对比报告再定怎么统一。

### 陪跑员「编辑置顶」页 List 末行字号审计误报（从 Jayden23018/blind-run-ios#629 移来，2026-12-01）

- [ ] `testVolunteerHomePinnedEditPassesAuditInLightDarkAndLargestText` 只在 `List` 最后一行（「其他卡片」组的「陪伴时长」）报 `Dynamic Type font sizes are partially unsupported`，AX5 截图里字明显放大，用户可见行为正常。同类误报的成例见记忆 `list-rows-false-dynamic-type-audit`（新网格改用 `EagerColumnGrid`）。负责人 09-24 定不加审计白名单。
