# BACKLOG

## 待真机补测

合并时没跑真机的改动记在这里。负责人以后统一跑。跑过就删掉那一条，把结果写到对应 PR 的评论里。

### 星火页 v2：真实接口、三个范围、跟随明暗（2026-11-29，backend#378）

只过了编译门禁，单测与 UI 测试都没跑。要在 iPhone 111 上补：
- 单测 suite：`XinghuoSnapshotTests`、`XinghuoLayoutAndStateTests`、`XinghuoColorContrastTests`、`LowVisionChannelTests`。
- UI 用例：`AccessibilityAuditTests` 的 `testBlindXinghuoPageShowsSummaryAndPassesAudit`（亮 / 暗 / AX5 亮 / AX5 暗）、
  `testVolunteerXinghuoPageShowsSummaryAndPassesAudit`、`testXinghuoFailureShowsReloadWithoutNumbers`；`ScreenTourTests.testTour_B30_Xinghuo`。
- 真 key 构建目视：附近那一档柔光、绳、3 公里圈是否和高德底图对齐（亮 / 暗，3 公里和 10 公里各看一次）；范围切换是否顺。
- 其他地图没被带坏：约跑页选点、两端订单页、轨迹回放、跑步记录（这次删了 `AMapContainer` 里星火专用的代码）。

### 约跑页：定位没回来时不再用演示坐标下单（2026-11-27）

负责人 2026-11-27 定：本次直接合并，不跑真机。7 个单测 suite 已在 2026-11-27 晚补跑（iPhone 16 Pro，`145033be`，passed=83 failed=0），复现用例没看过它先失败。下面两条手动步骤还没做。

- [ ] 手动（演示云端，不是 Mock），定位没到：趁定位还没回来时进约跑页（例如刚授权那一下；系统可能直接给缓存位置，复现不出就跳过）。出发点应显示「还没拿到当前位置」。点「开始找陪跑员」应转圈最多 5 秒，仍没有定位时提示「还没拿到当前位置，请稍等再点，或选常用地点。」。定位回来后红字消失。
- [ ] 手动，临时精确位置：系统设置里关掉本 App 的「精确位置」，进约跑页，点「开始找陪跑员」，系统框选「允许一次」。应直接下单成功，出发点是当前位置，不用点第二次。

### 约跑页「目前附近无志愿者」提示卡（Jayden23018/guiderun-ios#1047，2026-11-27 合并）

- [ ] 打开 VoiceOver 用耳朵听一遍焦点顺序和结果通告，然后归档 OpenSpec `add-nearby-volunteers-notice`（任务 2.3）。
- [ ] 连真实后端联调一次（需要后端新端点已部署）。
