# TestFlight 外部测试 · Test Information 草稿

> 起草 2026-09-27，基线 `origin/main` @ `b3b17ed`。对应 `pre-launch-checklist.md` §C0「写好 Beta App Description
> 与审核备注草稿」、§C0.5 第 7 步；依据 `review/testflight-readiness-20260927.md` §2 ⑤、
> `research/testflight-readiness-delta-20260927.md` §4（两份都在 PR #235）。
>
> **本文件是草稿源，填进 App Store Connect 时整段复制。** 改了功能 / 改了后端配置，先改这里再改 ASC。

## 0. 填表前还缺什么

| 项 | 状态 |
|---|---|
| 审核专用账号（盲人 + 陪跑员各一） | ✅ 后端已建好（[blind-run-backend#454](https://github.com/Jayden23018/blind-run-backend/issues/454) 2026-09-30 答复；[#641](https://github.com/Jayden23018/blind-run-backend/issues/641) 2026-10-15 核对，生产固定验证码名单只剩这一对）。号码与验证码**只填进 ASC 的 Sign-in 字段，不写进本仓库**（公开仓库），原文去 #454 看。要点见 §2.3 |
| 录屏链接 | ⏳ 2026-11-26 送审版（构建 945）没放录屏，§2.2 也去掉了 `VIDEO` 一行。录好后在第一段后面加回 `VIDEO of the full two-device flow: <链接>`，并删掉 "The app is free, with no in-app purchases or ads." 一句：§2.2 现在填好号码后是 3991 字节，不删会超 4000 |
| 联系人姓名 / 电话 / 邮箱、Feedback Email | ⏳ 负责人定 |
| 时区问题 | ✅ 代码已修（formatter 固定按 `Asia/Shanghai` 生成与解析，见 §4 第 1 条，跟踪 [#236](https://github.com/Jayden23018/blind-run-ios/issues/236)，修复提交 `fb10c7e7`）。送审构建 945（`916b6abf`）已含该提交，所以 2026-11-26 从 §2.2 删掉了「把设备时区切到上海」那一步 |
| 开跑同意闸 | 🟡 跑者端汇合屏已加「开始跑步」（feat/blind-start-run-button，2026-10-06），§2.2 第 6 步与 §3 已按新流程改写、不再等「开跑 + 15 分钟」。**只对含这个改动的构建成立**：上传前确认构建号晚于它合并的那次提交，否则审核员按新步骤会被 409 拦住 |
| iPad | 已定只支持 iPhone（2026-09-30，`TARGETED_DEVICE_FAMILY = 1`）。备注没提 iPad，不用改 |

## 1. Beta App Description

测试员在 TestFlight 邀请里看到这一段。**只写当期构建里真有的功能**（`pre-launch-checklist.md` §B1），
§B2 里的不写（隐私号中转、iPad / 横屏、固定搭档、用户侧客服入口）。

### 中文

```text
助盲跑是一款帮视障跑者预约志愿陪跑员的 App。跑者用语音或读屏说出出发地点和时间，系统就近派单给已实名、已审核的陪跑员；陪跑员接单后出发，双方能看到彼此位置，见面后一起跑步，跑完生成跑步记录。

整个 App 按 VoiceOver 设计，跑者端所有操作都能不看屏幕完成。

本轮想请你重点试这几件事：
1. 用 VoiceOver 走一遍：登录、预约陪跑、查看订单进度。哪里读不出来、顺序乱、按钮找不到，请告诉我们。
2. 语音预约：说出地点和时间，看识别和确认是否顺利。
3. 陪跑员出发后，跑者端能否及时听到「正在赶来」「已到达」等进度播报。
4. 跑步中的节奏提示、暂停，以及跑完后的跑步记录。
5. 紧急联系人的添加与管理。

请注意：
- 预约开始时间至少在 30 分钟以后，最远 7 天；晚上 22:00 到早上 05:00 之间不提供陪跑。
- 求助按钮只在陪跑进行中可用，会真实通知我们的客服并尝试联系你的紧急联系人，测试时请不要按。
- 这是测试版，请勿把它当作唯一的安全保障。

有问题请直接回复邀请邮件。
```

### English

```text
AidRun helps blind and low-vision runners book a volunteer running guide. The runner says where and when they want to run — by voice or with VoiceOver — and the app dispatches the request to nearby volunteers whose identity has been verified and approved. Once a volunteer accepts, both sides can see each other's location on the way, meet up, run together, and get a run record afterwards.

The whole app is designed for VoiceOver; everything on the runner side can be done without looking at the screen.

In this round we would especially like you to try:
1. Signing in, booking a run and following the order status with VoiceOver on. Tell us where something is not read out, the reading order is confusing, or a button is hard to find.
2. Voice booking: saying the place and time, and confirming them.
3. After the volunteer sets off, whether the runner hears progress updates such as "on the way" and "arrived" in time.
4. Pace cues and pausing during the run, and the run record afterwards.
5. Adding and managing emergency contacts.

Please note:
- A run must start at least 30 minutes from now and at most 7 days ahead. Runs are not available between 22:00 and 05:00.
- The help (SOS) button is only available during an active run. It alerts our support team for real and tries to reach your emergency contact, so please do not press it while testing.
- This is a beta. Do not rely on it as your only safety measure.

To report a problem, just reply to the invitation email.
```

## 2. Beta App Review Information

### 2.1 字段对照

| ASC 字段 | 填什么 |
|---|---|
| Sign-in required | 勾选 |
| User name | 审核跑者账号的手机号（§2.3） |
| Password | 固定验证码（§2.3） |
| Review Notes | §2.2 整段。Apple 帮助页写的上限是 4000 **字节**（UTF-8），不是字符；中文按 3 字节计。把 `<VOLUNTEER_PHONE>` 换成号码后是 3991 字节（2026-11-30 算，1.0.2 改了两句），改一个字都要重算 |
| Contact | ⏳ |

ASC 的 Sign-in 字段只有一组用户名 + 密码，所以填**跑者**账号。陪跑员账号写进备注：Apple 帮助页
「Platform version information」原文是 "Details for additional accounts should be included in the Notes field."（2026-11-25 读）。
本仓库是公开的，草稿里只写占位 `<VOLUNTEER_PHONE>`，填 ASC 时换成后端私有仓库 `docs/test-accounts.md` §2.3 的陪跑员号码。

### 2.2 Review Notes（英文，填进 ASC）

```text
GuideRun (助盲跑, UI in Simplified Chinese) matches blind and low-vision runners with volunteer running guides. The core flow needs TWO accounts on TWO iPhones: a Runner (books a run) and a Volunteer (accepts it). With only the Runner signed in, a booking waits and then ends with "no guide found"; this is expected. Bookings from the review accounts go only to the review Volunteer, never to real users. The app is free, with no in-app purchases or ads.

SIGN IN
Runner device: use the phone number and fixed code from the Sign-in field. Volunteer device: phone <VOLUNTEER_PHONE>, same fixed code. Enter the number, tap the button to get a code, then enter the code. No SMS is sent to these test numbers. Both accounts are already verified; no ID or face check will be asked. The review accounts are not limited to our service hours.

BEFORE YOU START (both devices)
1. Runs cannot overlap 22:00-05:00 China time, which is 06:00-13:00 US Pacific Standard Time. Please book a start time after 13:30 PST.
2. Allow Location on both devices. Keep the two devices within 5 km of each other.

STEPS (about 25 minutes, mostly waiting)
1. Volunteer device: sign in, swipe the slider "向右滑动，我现在有空陪跑" to the right, keep the app open in the foreground.
2. Runner device: sign in, tap "预约新的陪跑" (book a run). Keep the current location as the start point; address search only covers mainland China. Choose today and the earliest time slot, then tap "开始找陪跑员" (find a guide).
3. Volunteer device: an invitation appears, usually within a minute. Tap "接下这次陪跑" (accept).
4. The first run between two accounts has an "intro call" step. You do NOT need to call. Volunteer: tap "填写见面安排" (meetup plan), set the start time to about 35 minutes from now, then tap the submit button ("提交..."). Runner: tap "确认见面安排" (confirm). Please do not dial any number shown; they are test numbers.
5. Volunteer: tap "我出发了" (on my way), then "我已到达集合点" (arrived). The runner device shows the volunteer's progress.
6. Runner: tap "开始跑步" (start run). It is accepted from 15 minutes BEFORE the planned start time; an earlier tap only reads a "too early" message.
7. Volunteer: press and hold "结束陪跑" (finish) for 2 seconds. Both devices show the completed run.

OUTSIDE MAINLAND CHINA
Maps and address search come from AMap (Gaode), a mainland-China provider, and may show little outside China. The order flow does not depend on them; matching is by distance.

PERMISSIONS
- Location (When In Use): sets the start point, matches nearby volunteers, and shares both people's positions from "on my way" until the run ends. Background location is on only in that window, because the volunteer often switches to a navigation app and the waiting runner must see them coming. We never request Always.
- Microphone + Speech Recognition: optional dictation in text fields (place search, notes, messages, feedback, reports), so blind users can speak instead of type. Only while the dictation button is active.
- Motion & Fitness: steps, cadence and elevation gain, recorded only during a run and shown in the run record. Optional.
- Camera: volunteer liveness check at sign-up. The review accounts are already verified.
- Notifications: new orders and order status.

NO HIDDEN FEATURES (Guideline 2.5.19)
No hidden, dormant or remotely enabled features. Our development-only mock server and server switcher are compiled out of this build; it always uses our production server. The 星火 tab shows only aggregated counts of volunteers and runners on a map.

HELP / SOS - PLEASE DO NOT TRIGGER
The help (SOS) button only sends an alert while a run is in progress. The alert goes to our real support staff, and the server texts the account's emergency contact. It does not call the police or an ambulance. At any other time the help button only offers to dial the emergency contact or 110/120. Please do not dial them either.
```

### 2.3 账号（✅ 后端已建好；号码不进本仓库）

号码和验证码见后端私有仓库 [#454](https://github.com/Jayden23018/blind-run-backend/issues/454) 2026-09-30 的答复，填 ASC 时从那里复制。
本仓库是公开的，这里只记会影响填表和审核的事实：

- **跑者审核号**（填进 Sign-in 字段）：已实名；紧急联系人 1 个，填的是团队自己的号码 —— 审核员误触求助时短信发到我们自己手里；没有未完成的订单。
- **陪跑员审核号**：已认证，人脸和资质已批，必修培训已完成，上报位置后可以收到派单。
- **验证码固定，内测期内不关**。唯一开关是生产启动参数 `-Dsms.test-phones`。**审核结束后通知后端把这对号移除**：两个号连号、可枚举，等于免密登录（#454、#641）。
- 两个号码属于真实可分配的号段，不保证是空号 ⇒ §2.2 里「Please do not dial any number shown」要保留。
- 这两个号第一次配对会走通话磨合，审核员两边各点一次「合适」就能过，后端不需要预置磨合记录。

## 3. 录屏脚本（两台手机）

给审核员看的是「两端怎么配合走完一单」，不是宣传片。画面按时间顺序拼两台手机（左右分屏或交替切），
**等待段直接剪掉，字幕注明「此处等待约 N 分钟」**。按钮名以 `origin/main` @ `b3b17ed` 的界面原文为准，
改版后先对一遍再拍。

**文案红线（AGENTS.md §6，字幕、旁白、画面都适用）**：
- 不说、不写「已通知家属」「联系人已收到短信」「短信已送达」，也不写任何意思相同的话
- 录屏**不触发求助**，也不演示拨号；求助入口只拍到它存在

### 3.1 拍摄前

| 项 | A = 陪跑员手机 | B = 跑者手机 |
|---|---|---|
| 账号 | 审核陪跑员账号（§2.3） | 审核跑者账号（§2.3） |
| 时区 | 不用改（构建 945 起按北京时间提交，审核备注已不要求切时区） | 同左 |
| 定位 | 允许；两台手机放在一起 | 同左 |
| 屏幕录制 | 控制中心开录屏，**关麦克风**（避免录进周围人声） | 同左 |
| 账号状态 | 没有进行中的单 | 没有未完成的单（最多 3 张，且时段冲突会被拒） |

开拍时刻：北京时间 05:00–21:00 之间（整段行程不能碰 22:00–05:00，含跑步时长）。审核号不受开放城市和值守时段限制，在哪儿拍都行。

> 2026-11-25 按 `origin/main` @ `ec77ea8e` 改第 4–7、12、13 步：约跑改成先匹配后通话（#806、#917），陪跑员填见面安排、跑者确认；按钮名逐个 `git grep` 过，第 6 步改开跑时间那一下没有真机走过，拍的时候顺便验。

### 3.2 步骤

| # | 手机 | 操作 | 画面上应看到 |
|---|---|---|---|
| 1 | A | 登录：输入手机号 →「获取验证码」→ 输入固定验证码 →「登录」 | 陪跑员首页 |
| 2 | A | 滑块「向右滑动，我现在有空陪跑」滑到底 | 滑块变为「接单中」。**之后 A 一直停在前台**，进后台超过 30 秒会收不到派单 |
| 3 | B | 同样登录 | 跑者首页 |
| 4 | B | 「预约新的陪跑」→ 出发点保留当前位置 → 日期选今天、时段选最早一档 →「开始找陪跑员」 | 「正在匹配陪跑员」 |
| 5 | A | 等邀请弹出（一般 1 分钟内），点「接下这次陪跑」 | 进入「先通个电话」 |
| 6 | A | 「填写见面安排」→ 开跑时间改成约 35 分钟后 → 点底部提交按钮（「提交，请跑者确认」或「提交跑者确认」） | A 显示「已提交见面安排」；**不点**任何拨号按钮 |
| 7 | B | 「确认见面安排」 | 两端进入「约好」 |
| 8 | A | 「我出发了」 | B 显示「…正在赶来」 |
| 9 | A | 「我已到达集合点」 | B 显示「…已到达」 |
| — | | ✂️ **剪掉等待**：一直等到**计划开跑时刻前 15 分钟以内**（「开始跑步」的时间闸，见 §4 第 5 条）。字幕：「此处等待约 N 分钟」 | |
| 10 | B | 「开始跑步」 | B 播「准备开始」「握好引导绳」三秒倒计时；A 同时切到跑步中页 |
| 11 | A、B | 各拍一下跑步中页面，镜头带过求助入口（A 右上角「求助与安全」、B 的「一键求助」）**但不点** | 字幕：「求助仅在跑步中可用，审核时请勿触发」 |
| 12 | A | 按住「结束陪跑」2 秒 | 两端都显示「服务已完成」 |
| 13 | B | 在完成页稍停，让镜头带到跑步数据，然后点「返回首页」 | 结束录屏 |

步骤 10 如果早于「开跑前 15 分钟」点，B 会念「还没到可以开始跑步的时间，请稍后再按。」，这段要剪掉。

### 3.3 拍完

- 两段录屏按上表顺序剪成一个视频，**时长控制在 5 分钟内**，上传到审核员打开链接就能看、不用登录的位置，按 §0「录屏链接」那一行加回 §2.2
- 回看一遍：画面里有没有露出真实手机号（通话磨合页会显示号码）、有没有露出紧急联系人信息。露了就打码

## 4. 起草时核实过的事实

每条都是改了就要回来改 §1–§3 的前提。

1. **时区**：`BlindBookingView.makeCreateOrderRequest`（`blindRun/BlindRunner/BlindBookingView.swift:930`）用
   `DateFormatter.aidRunBackendLocalDateTime`（`blindRun/Core/Models/OrderDisplayHelpers.swift:1084`）格式化，
   该 formatter 原先**没设 `timeZone`** ⇒ 用设备时区；后端把无偏移的本地时间按 `Asia/Shanghai` 解释
   （后端 `DemoApplication.java:51`，契约 `OpenApiConfig` 时间约定）。美西设备比北京慢 15 小时，
   选「40 分钟后」在后端看来是十几小时前 ⇒ 400。**已修（#236）**：formatter 现在固定 `Asia/Shanghai`，
   夜间窗口也按北京钟点判，用例见 `blindRunTests/BackendTimeZoneTests.swift`。含此修复的构建上传前，
   仍靠「切设备时区到北京」规避。
2. **下单限制**（契约 `POST /api/orders` 描述，`docs/api_spec.yaml` 约 1420–1440 行）：≥ 30 分钟后、≤ 7 天、
   时长 ≤ 300 分钟、整段不碰 `[22:00, 05:00)`、最多 3 张未完成、与已有单时段冲突拒绝；
   跑者须已实名且至少 1 个紧急联系人。
3. **派单**：第 1/2/3 轮半径 5 / 10 / 20 km（后端 `application.properties` `app.dispatch.round*-distance-km`）；
   陪跑员位置在 Redis 只留 30 秒，断线或 App 进后台超过 30 秒就收不到派单（后端 `docs/test-accounts.md` §4.7）。
4. **通话磨合**：`app.intro-call.enabled=true`，两人没磨合过、且离开跑还塞得下 20 分钟窗口时必须先走这一步；
   两个表态按钮不要求先拨号（`VolunteerIntroCallView` / `BlindIntroCallView` 的按钮只受提交中状态禁用）。
5. **开跑时间闸**：「已出发」最早开跑前 60 分钟，「开始陪跑」最早开跑前 15 分钟
   （后端 `app.order.en-route-earliest-minutes` / `start-service-earliest-minutes`）。
   开跑前 > 240 分钟被接单会进 `SCHEDULED_CONFIRMED`，多一步临期确认 ⇒ 备注里写 30–35 分钟。
   **还有一道同意闸**：陪跑员调 `/start-service` 时，跑者没确认过（`blindStartConfirmedAt == null`）
   就回 409 `BLIND_CONFIRMATION_PENDING`，直到 `plannedStartTime + 15 分钟` 才放行
   （后端 `OrderLifecycleService.startService` 约 221–250 行，`app.order.blind-confirm-grace-minutes=15`）。
   跑者自己调 `/start-service` 等同确认 + 开始（后端 #346），不过同意闸、只过时间闸。
   2026-10-06 起跑者端汇合屏的主按钮就是「开始跑步」（`BlindOrderStatusViewModel.startRun`）⇒
   审核流程改由跑者按，开跑前 15 分钟起可按，下单到开跑约等 15–20 分钟。
   旧构建（没有这个按钮）里只能由陪跑员在**开跑 + 15 分钟**之后开始。
   跟踪在 [blind-run-backend#307](https://github.com/Jayden23018/blind-run-backend/issues/307)。
6. **结束**：`/finish` 没有时间闸；陪跑员在界面上长按 2 秒（`VolunteerOrderFlowViews.swift` 约 3119–3141 行）。
7. **境外坐标**：`BackendCoordinateNormalizer.wgs84ToGCJ02` 在中国境外原样返回（`blindRun/Map/CoordinateSystem.swift`），
   契约对起点经纬度只有 ±90 / ±180 的范围校验 ⇒ 境外能下单、能按距离派单。
   ⚠️ **高德底图在境外实际显示成什么没有实测**，备注里的措辞因此只说「可能细节很少」。
8. **后台定位**：只申请 When In Use（`LocationService.requestPermission`）；`allowsBackgroundLocationUpdates`
   在同行三态（`DRIVER_EN_ROUTE` / `DRIVER_ARRIVED` / `IN_PROGRESS`）打开（#523，`LiveEscortSessionCoordinator.evaluateSession` →
   `LocationService.setEscortLocationMode`），跑步专用的增强精度只在 `IN_PROGRESS`。位置共享从 `DRIVER_EN_ROUTE` 起（`isSessionEligible`）。
9. **运动数据**：只在 `IN_PROGRESS` 记录（`LiveEscortSessionCoordinator.syncMotionRecording`），两个角色都记。
10. **权限文案**：`blindRun/Info.plist` 与 pbxproj 的 `INFOPLIST_KEY_NSLocationWhenInUseUsageDescription`；
   App 没有 `.lproj`，界面只有简体中文。
