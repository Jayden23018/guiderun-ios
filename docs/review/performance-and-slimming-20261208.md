# 性能与瘦身审查（2026-12-08）

负责人要求：不改界面和功能，精简代码、提升性能。负责人选的指标：跑步中耗电与 CPU、冷启动时间、页面卡顿与重绘；代码这边选删未用代码、删重复、拆大文件。

## 怎么查的

- 代码量：App 代码 571 个文件、116,379 行（`find blindRun -name '*.swift' | xargs cat | wc -l`）。
- 重复：`jscpd blindRun --format swift --min-tokens 50`，82 段克隆、824 行，占 0.71%（11-08 是 0.78%）。最长一段 29 行（两端设置页）。
- 死代码：真机 `build-for-testing` 出索引库后 `periphery scan --skip-build --index-store-path … --retain-codable-properties`，共 228 处，其中 App target 未用 132 处、只写不读 48 处。
- 性能：三路只读子代理分别查跑步中耗电、冷启动、SwiftUI 重绘。下面每条带 `文件:行号` 的结论来自它们的报告；主会话改过的那几条都读过源码。**没有用 Instruments 实测过任何一条**，影响等级是按代码推断的。

## 结论

不改行为能删的代码量很小：删了 130 行，拆了两个超千行文件。性能上，能确定的浪费主要是「同一份数据请求两遍」和「全局对象被很多整页订阅」。前者已修一处（陪跑员端 `/track` 每 10 秒拉两遍），后者要改订阅结构，属于要负责人拍板的改动。

## 已改（PR #1099 与其上叠的性能 PR）

| 项 | 位置 | 改法 |
|---|---|---|
| 删未用代码 130 行 | 8 个文件 | 只删非红线、全仓无引用的声明 |
| 拆大文件 | `OrderDisplayHelpers.swift` 1219→797、`SpeechInputService.swift` 1032→656 | 只搬家，搬动前后行的多重集合相同 |
| 陪跑员端 `/track` 每 10 秒拉两次 | `VolunteerInServiceViewModel.swift` `refreshBlindStatsIfNeeded` | 拉到后 `submitTrackStats`，复位锁屏卡的节流器（盲人端早就这样做） |
| `liveRunRoute` 每 10 秒发布、没人读 | 两端订单页 view model | 删掉 |
| 锁屏实时活动每 10 秒更新一次，数字没变也更新 | `RunLiveActivityController.swift` `sync` | 内容相同就跳过 |
| 语音服务每念一句让全 App 重算 3–5 次 | `SpeechService.swift` | 三个没人在 body 里读的属性不再 `@Published`；`isSpeaking` 值不变不写 |
| 轮询完成时原地删不存在的元素也会发布 | `AppRealtimeCoordinator+OrderTracking.swift` `completeOrderRefresh` | 先判在不在 |
| 首帧前就建音频引擎 | `SpeechInputService.swift` | 第一次开麦才建。语音识别器照旧启动时建：第一次开麦要读它的 `isAvailable`，刚建出来就读是否可靠没核实（复核 Nit） |
| 标签栏外观随根视图每次重算重设 | `FlowTabBarAppearance.swift` | 只设一次（颜色本身随明暗动态取值） |
| 每条消息、每秒的闸门都新建 `ISO8601DateFormatter` | `AppRealtimeCoordinator+ConnectionState.swift`、`StringAndDateHelpers.swift` | 用缓存实例，选项相同 |
| 卡顿看门狗每秒精确唤醒 | `blindRunApp.swift` | 加 250ms 合并余量 |
| 折线签名逐点格式化字符串 | `AMapContainer.swift` | 改成直接比原始经纬度 |

## 要负责人拍板（会改行为，没改）

1. **跑步中订单详情每 5 秒轮询一次**，WebSocket 连着也照轮（`Core/OrderLiveTrack.swift:191-212`，`EnvironmentConfig.swift:110`）。加上每 5 秒的位置帧、每 10 秒的 `/track`，三条节奏不对齐，蜂窝网络没有空闲窗口。建议：WebSocket 连着时降到 15–30 秒，断开时仍 5 秒。风险：漏收状态推送时，状态变化最多晚 15–30 秒才显示。
2. **跑步全程用导航级定位** `kCLLocationAccuracyBestForNavigation`（`Map/LocationService.swift:431-433`）；盲人在家等陪跑员时（`DRIVER_EN_ROUTE`，可能 30–60 分钟）后台也是 `Best`。建议改 `Best` / 等人时 `NearestTenMeters`，必须先真机比对轨迹质量与距离提醒。
3. **`/track` 每 10 秒下载两条完整轨迹**，跑步中只用到统计数字（`OrderTrackModels.swift:113-122`），一小时后每次约 100KB。要后端加一个只返回统计的接口，属于契约改动。
4. **`LocationService.currentLocation` 被 9 个以上整页订阅**，跑步配速下约每 2 秒让根视图、两个 Tab 容器、首页、星火页全部重算（`ContentView.swift:230`、`BlindRunnerHomeView.swift:476`、`VolunteerTabView.swift:32` 等）。改法是把权限状态拆成单独的小对象，只有读坐标的页面订阅坐标。改动面大，涉及求助警报（`VolunteerGlobalEmergencyAlert.swift:205` 必须继续订阅）。
5. **陪跑员汇合页罗盘朝向挂在整页上**（`VolunteerInServiceView.swift:45`），转一次身整页重建约 10 次；**陪跑员订单页与跑步中页整页包在每秒一拍的 `TimelineView` 里**（`VolunteerInServiceView.swift:109-113`、`+Flow.swift:11-18`）。两处子树里都有求助入口与读屏通告，改法是把订阅下沉到叶子视图。
6. **语音播报后音频会话从不停用**（`SpeechInputService` 的 `activatePlayback`，无 `setActive(false)`），配 `.duckOthers` 时别的 App 的音乐可能一直被压低。要真机人耳确认。
7. **已登录冷启动要等 3–4 次串行网络往返**首页才能操作（`AppState+Session.swift:27` → `ContentView.swift:89-119` → `BlindRunnerHomeView.swift:262-310`）。`/active` 与 `/mine` 可以并发（代码里已有 `ponytail` 注释）。前两步涉及会话恢复语义，属红线。
8. **陪跑员冷启动把资料加载跑两遍**（`ContentView.swift:259` 路由键含审核状态），首页先挂上又拆掉，读屏会听到页面切两次。要真机抓网络日志确认。
9. **每次冷启动删掉再写回同一个 token**（`KeychainTokenStore.swift:94-95`），每个要登录的请求都读一次 Keychain（`SessionTokenRefresher.swift:117-119`）。红线（认证）。

## 顺带发现的正确性问题（不是性能）

- `VolunteerTabView.TabBarAccessibilityHider.updateUIView`（`VolunteerTabView.swift:334-340`）每次重绘都写 `accessibilityElements = nil`，会冲掉 `EscortTrackConsentOverlay`、`SessionLifecycleStatusModifier` 设的「对读屏隐藏」。`HostedContainersAccessibilityHider.swift:32-35` 为同一个问题加过翻转闸，这里没加。陪跑员端遮罩打开期间来一个定位点或一次播报，背后的标签栏可能重新暴露给读屏。要真机用 Accessibility Inspector 确认。

## 没改、只报告（红线或画廊）

- Periphery 报出、在订单页、SOS、通话磨合、实名、隐私里的未用声明（清单见 PR #1099「看到但没处理」）。
- 只被组件画廊引用的旧 v2 组件：11-08 定过画廊保留。

## 怎么判改对了

- 编译：`build-for-testing` 通过。
- 性能收益要真机量，按同一台 iPhone、同一场景前后各 5 次取中位数：
  - 跑步中：Instruments Energy Log 跑 30 分钟陪跑，看网络请求数（陪跑员端 `/track` 应从每 10 秒 2 次降到 1 次）与 CPU。
  - 冷启动：Release 包 App Launch 模板。
  - 重绘：在订单页 body 加 `Self._printChanges()`，数播报一句话触发几次重算。

## 复核触发条件

上面「要负责人拍板」任一项被做；`LocationService` / `VoiceService` 的发布属性有增减；跑步中的轮询节奏改动。
