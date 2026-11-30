# BACKLOG

## 待真机补测

合并时没跑真机的改动记在这里。负责人以后统一跑。跑过就删掉那一条，把结果写到对应 PR 的评论里。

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
