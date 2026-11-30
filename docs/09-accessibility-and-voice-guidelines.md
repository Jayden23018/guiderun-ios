# AidRun Accessibility and Voice Guidelines

本文档定义 AidRun iOS 上线版客户端的无障碍、TTS 和语音输入规则。盲人端体验优先级高于视觉装饰，所有交互必须服务于真实可用的安全订单闭环。

## 1. Principles

- 盲人端语音优先，屏幕辅助。
- 交互保持极简，减少层级、复杂表单和并列选择。
- 关键操作使用大按钮，最小高度 64pt。
- 支持系统深色 / 浅色模式，但优先保证可读性、对比度和按钮清晰度。
- VoiceOver、TTS、“重复当前状态”按钮同时存在，互不替代。

## 2. Required TTS Nodes

Use iOS native `AVSpeechSynthesizer` for TTS.

**语速跟随用户，不写死默认值。** 每一条 utterance 都必须经 `VoiceService.makeUtterance`
（`blindRun/Voice/SpeechService.swift`）构造，它打开 `prefersAssistiveTechnologySettings` ——
VoiceOver 在跑时系统用**用户自己选的音色与语速**覆盖我们写的值，VoiceOver 没开时才用我们的值
（`AVSpeechSynthesis.h`，`API_AVAILABLE(ios(14.0))`，本仓库部署目标 16.0 所以不需要 `#available`）。

- 这个标志的**出厂值是 `false`**（实测）。不显式打开，App 的每一句播报都锁死在
  `AVSpeechUtteranceDefaultSpeechRate`，而读屏用户日常把语速调得远高于默认 —— 越熟练的用户越难受，
  且同一句话的 VoiceOver 通告与合成器快慢不一，两条通道互相拖。
- `AVSpeechSynthesisVoice(language: "zh-CN")` 与 `rate` 那两行**不要删**：VoiceOver 没开时
  （低视力用户、明眼陪同者）它们仍是生效值。
- ⚠️ **语速在进程里测不出来。** 头文件写明 `querying the properties will not reflect the user's
  settings`，`utterance.rate` 永远读回我们写进去的值。单测只能断言开关本身
  （`testSpokenUtteranceFollowsTheUsersVoiceOverRateInsteadOfTheFixedDefault` + 一条验红对照），
  **听感必须真机开 VoiceOver 人耳验**。
- 未决：VoiceOver 开着时同一句会同时走通告与合成器，听感上是否成为「念两遍」**仍未在真机确认**。
  两条通道都不能砍（通告在 VoiceOver 忙时会被丢弃，而 SOS 不允许丢），要改先听。

必须播报：

- 进入盲人首页
- 下单前置条件缺失时的第一个可执行阻断原因（目前只有「请先添加紧急联系人并设置主联系人」这一档；视障跑者不再实名，#767）
- 紧急联系人新增 / 编辑 / 删除 / 设为主联系人成功后的结果与当前联系人数量或主联系人
- 紧急联系人数量达到 5 个上限、以及只剩 1 个不可删除的限制说明
- 语音下单的读回整单：**用户原话 + 最终要下的单（出发地点 + 结束地点 + 预约时间 + 时长）+ 三条出路**。三段缺一不可 —— 没有原话分不清是自己说错还是系统听错；没有整单不知道默认值补了什么；没有出路，看不见屏幕的人不会自己发现还能改
  - 出路那句逐字是：**"说「确认」就下单；要改哪一项直接说，比如「时间改成明天早上九点」；要整句重说就说「重说」。"**（2026-08-10）
  - **中间那条必须念，而且必须带例句。** 定点修改是 2026-08-10 才有的能力，不念出来，看得见屏幕的人也发现不了，何况看不见的；只说"要改就直接说"而不给例子，用户不知道该怎么组织这句话（WCAG 3.3.2 对输入格式给示例，语音场景尤其如此）
  - **教的词必须真的生效。** 出路里念的「确认」「重说」都在本地整串直通表里；表里删词或后端改判定时，这一句要跟着改（对撞由 `scripts/validate-voice-intent-words.mjs` 钉住）
  - 缺预约时间而不能下单时，那句也先教**直接说时间**（"直接说时间就行，比如「明天早上八点」"），「重说」退为第二条出路 —— 补一个槽位不再需要把整句重说一遍，而少说一整句就是少一次出错的机会
  - 用户点名要改某一项却没给值时（"我想改一下终点"），**播后端给的定向追问语**（"好的，请说新的结束地点"）。这一句本地拼不出来 —— 读回的措辞规则（只念 POI 名不念门牌）在后端
  - 确认轮的网络失败**不得说成"没听懂"**：识别是成功的，改说法一点用都没有。要说清这次没听明白你想改什么，并把断网仍然可用的那两条出路（确认 / 重说）念出来
- 语音下单的结束地点（2026-08-09）：**只有说了才念，而且必须紧跟出发地点念**。起终点由大模型抽取，抽反了只有读回能被发现，两句挨着才听得出来；中间隔着预约时间就听不出来了。没说终点时**一个字都不提** —— 空的语义是「用户未指定」，不是「原路返回起点」，多播一句「本次没有结束地点」会让人以为系统漏听了他没说过的话。说了地名但查不到坐标时**照样带着地名下单**，并加一句「这个地点没能定位到，志愿者会看到这个名字」；静默丢掉的话，用户明明说了却听不到，无从分辨是没听到还是没存下
- 语音下单的**出发地候选消歧**（2026-08-10，N48）：出发地撞了同名地点时，**先念候选让用户挑，再读回整单**
  - 念的是**后端给的那句**（「找到3个地点，请说第几个。第一个，五角场，杨浦区，距您800米。」）。名称 + 行政区 + 距离只有后端知道，客户端拼不出来；本地兜底那句念不出距离，是降级不是等价物
  - **最多 3 个，由后端截断。** 纯听觉、且要同时理解句子内容时，人平均只能记住约 3 项（常说的 7±2 是视觉呈现、无并发理解任务下的数字）。**别在客户端放开这个上限**，也别指望用户能从 5 个里挑
  - **必须排在读回之前。** 读回念的是「我们的最佳猜测」，用户听完多半就说「确认」—— 如果第一条不是他要的那个，错地点已经被确认下单，而读回念得很顺，他无从分辨
  - **教的序数必须真的生效**（同上面那条「教的词必须真的生效」，但方向相反）：前三张词表查的是「本地认的词后端会不会判成别的」，序数这张查的是「**后端念给用户的词本地认不认得**」—— 系统念「第二个」而本地只认「第2个」，盲人照着念却不生效，屏幕上没有任何东西能让他发现。由 `scripts/validate-voice-intent-words.mjs` 读后端 `VoiceOrderService.ORDINALS` 钉住
  - 只念了 2 个就**不许认「第三个」** —— 那是让用户挑一个不存在的地点
  - **挑不出来时替他挑了，就必须说出来**："没听清是第几个，先按第一个来。" 不丢回表单（手上已有可用的最佳猜测，读回会念出来、仍可说「重说」），但**静默取第一条不是可接受的结局** —— 那正是这批改动要消灭的失败
  - **终点永远不做候选**：起点 3 项 + 终点 3 项一次播完超过上面那条记忆上限。终点抽错走读回 + 「终点错了」
- 语音下单**听见了地名却没查到**时（2026-08-10）：读回**前**先说「没找到你说的那个地点，出发地先按当前位置来，要改就说『重说』」
  - 措辞说的是**「没找到」而不是「没听到」** —— 我们听到了，是查不到；说成没听到会让用户去重复一遍已经说对的话
  - 必须**说清楚起点现在是什么**，不说的话用户得从后面那句整单里自己推
  - 与时长夹取那句**一起说**，不是二选一：两件事都发生时两句都要念
  - ⚠️ 静默落回「当前位置」= **把人约到错误的起点**，而他全程听不出来。这是这条规则存在的全部理由
- 语音下单的**额外需求**（导盲犬 / 配速 / 本次备注，2026-08-15）：**抽到了就必须念，没抽到一个字都不念**
  - 三项都是「抽不出不追问」的可选槽位，但抽到了不念等于让用户无从发现抽错了。`hasGuideDog` 进派单**硬过滤**，抽错会静默缩放候选池，盲人全程听不出来
  - **`false` 也要念**（「导盲犬：本次不带」）：用户说了「今天不带」却一个字听不到，与「我们没听懂」无从区分
  - 备注**念原文，不许摘要**。摘要丢掉的必然是条件从句（「如果我说头晕就扶我坐下」），而那半句才是志愿者要执行的部分；更要命的是念摘要来核对摘要等于没核对
  - 空态**不念**（不说「导盲犬：未提及」）：读回本来就要 15~25 秒，逐项报空态会把它拉长到用户放弃
- 语音下单**说得太长**时（2026-08-15）：读回**前**先说「这句话超过 200 个字，我只能按关键词记，终点和备注可能没记下。缺了就说『重说』，讲短一点」
  - 触发条件是**转录长度**，不是备注长度：后端超过 200 字直接跳过大模型走纯正则，而终点没有正则实现、备注「只在触发大模型那次顺带抽」—— 两项一起消失，**全程零报错**
  - 对盲人这是最坏的一类失败：「我没说」和「我说了但因为太长被丢了」听起来完全一样，他只会以为自己没讲清楚，然后说一遍更长的
  - **不逐项列举丢了什么** —— 读回紧接着会把记下的念一遍，用户自己听得出缺口
  - **不做客户端截断**：截断丢的必然是句子后半段，理由同上面备注那条
- 语音下单的时长夹取：说的分钟数超出契约区间（10～300）时**必须说出"你说的是 X 分钟，超出了可预约范围，本次按 Y 预约"**，且这句要和读回拼成同一段（分两次播会让「重复一遍」念不到这句提示）。静默改动对听不见屏幕的人就是篡改。区间内的分钟数**原样采用，不取整** —— 就近 snap 到 6 个枚举档位已于 2026-08-06 删除，说「跑三个小时」就是 180 分钟
- 语音链路不可用时的降级（授权被拒 / recognizer 不可用）：必须播报原因并说明表单仍可用，**不得**先连问三轮"我再问一次"；看不见屏幕的人没有别的方式发现语音已经停了
- 订单提交成功
- 系统派单中
- 志愿者派单定位暂不可用时，可见文本与 TTS 均使用“定位暂不可用，可能无法收到派单”，并提供检查定位权限、等待设备获取位置的辅助提示。
- 志愿者已接单
- 志愿者已到达
- 服务已开始
- 服务已完成
- 求助已发出 / 求助未发出（盲人端 `IN_PROGRESS`；每次求助状态变化都要播报，见第 6 节）
- 错误提示

Implementation guidance:

- Use one shared `SpeechService`.
- ViewModels decide what to speak when state changes.
- Avoid repeated speech spam during polling by remembering the last spoken order status.
- Guided booking may speak on explicit step changes, submission, blocking errors, and "重复当前状态"; it must not speak long summaries after every text edit or every `DatePicker` adjustment.
- Provide a “重复当前状态” button on each key blind runner page. It must be a **visible button**, not an accessibility custom action — the latter is unreachable for low-vision users who do not run VoiceOver, and `XCUIElement.tap()` injects physical touches that bypass accessibility actions, so the rule would have no machine guard. On the blind runner home it sits at the right of the greeting row (2026-09-16).

## 3. VoiceOver Requirements

Every key control must include:

- `accessibilityLabel`
- `accessibilityHint`
- Correct accessibility traits, such as button, header, selected, disabled

Required coverage:

- Login phone input and code input
- Role switch controls
- Blind runner home status text
- Create booking fields
- Location permission prompt
- Submit booking button
- Cancel order button
- Blind-runner one-tap SOS button (`IN_PROGRESS` only): minimum 64pt, `accessibilityLabel` "一键求助，遇到紧急情况时点击", and a hint stating that a second confirmation is required and the current location will be reported
- Repeat current status button
- Volunteer availability switch
- Available order rows
- Accept, en-route, arrived, start-service, complete, and cancel (the volunteer has no SOS action in any status)
- Rating controls

## 3a. 系统无障碍开关（不只服务盲人）

这一组设置服务的是**另外几群人**，与看不看得见无关，而且开发者自己不打开就永远看不见问题 ——
所以每一条都要么有守卫、要么有用例，不靠自觉。

| 设置 | 我们怎么响应 | 强制手段 |
|---|---|---|
| 减弱动态效果（Reduce Motion）| 位移类动效（滑入 / 弹簧 / 缩放 / 动画滚动）降级为淡入淡出或瞬时到位。服务的是晕动症用户，位移越大越难受 | `guard.mjs` 的 `motion-not-gated`，自测 7 条 |
| 加粗文字（Bold Text）| **不需要写代码**：`AppFonts` 全部走系统文本样式（`.body` / `.title2.bold()`），系统自动加粗。反过来说，谁把字体换成自定义字族，这条就静默失效了 | —— |
| 增强对比度（Increase Contrast）| `HighContrastText` 读 `colorSchemeContrast`，切到更高对比的一组色 | `LowVisionChannelTests` 按 WCAG 相对亮度公式复算 |
| 按钮形状（Button Shapes）| `HighContrastText.buttonShapeOutlineIfNeeded` 给纯文字按钮补边框 | 同上 |
| 不使用颜色区分（Differentiate Without Color）| 进度点用实心/空心，倒计时进入危险档补感叹号 | `StepProgressDot` 的用例 |
| 更大字体（Dynamic Type）| 不写死 pt。确需固定视觉尺寸时用 `@ScaledMetric(relativeTo:)`，**不要**用 `minimumScaleFactor` 顶替 —— 后者只会缩小，永远不会放大 | `AccessibilityAuditTests` 的 `.dynamicType` 审计 |

## 3b. 内容异步变化后，焦点要有落点

页面内容被网络回包换掉时，VoiceOver 焦点会被系统收走，落点不确定 —— 用户听到了播报，
抬手一滑却还在旧位置。**有 TTS 播报的地方就要有对应的焦点落点**，两条通道不许分家。

| 页面 | 什么变化 | 焦点落到 | 实现 |
|---|---|---|---|
| 订单状态 | `status` 推进（5 秒轮询 / WebSocket） | 状态卡 | `BlindOrderStatusView.statusHeaderFocused` |
| 盲人首页 | 订单出现 / 消失 | 有订单→深蓝订单卡；无订单→「预约新的陪跑」 | `BlindRunnerHomeView.focusedSection` |
| 历史订单 | 加载态消失 | 第一条记录 | `BlindRunHistoryView.focusedRecordID` |

两条通用约束：

- **只在值真的变了时移**，不是每次刷新都移 —— 轮询页每 5 秒抢一次焦点，等于用户没法读页面下半部分。
- **首次加载（nil → 有值）也要移**，那正是加载态消失、焦点被收走的时刻。

## 3c. Switch Control 与盲文屏幕输入：代码只守前置条件，结论必须人工验

这两条**没有自动化通道**。`performAccessibilityAudit` 查不到它们，XCUITest 也驱动不了
Switch Control 的扫描与 VoiceOver 转子。写在这里的是「代码这一侧要成立的前置条件」
加「人工怎么验」，**不要把前者当成后者已经做过**。

### 代码侧前置条件

- **不许有只能靠手势完成的操作。** 拖拽、捏合、双指旋转在 Switch Control 下不存在，
  在 VoiceOver 下也被接管。每个手势必须有等价的可激活控件或 `accessibilityAction`。
  - 已知唯一的手势控件是志愿者首页的派单面板：抓手有 `.onTapGesture`（循环换档）
    与 `.accessibilityAdjustableAction`（逐档，两端停住，`VolunteerDemandPanelDetent.adjusted(by:)`）。
    hint 里**不要**再写「上滑展开，下滑收起」—— 那是给手指说的，开着辅助技术照做没反应。
  - 可调整控件必须有 `accessibilityValue`，否则调完听不到调到了哪一档。
- **文本输入一律用标准控件**（`TextField` / `TextEditor` / `SecureField`，或包装
  `UITextField` 的 `UIViewRepresentable`）。盲文屏幕输入只对标准文本输入生效，
  自绘的输入控件它进不去。
  - 全仓唯一的包装件是 `LoginPhoneNumberField`（`LoginView.swift:42`），
    label / hint / value 与 `adjustsFontForContentSizeCategory` 都已设置。

### 人工验证清单（真机，各约 10 分钟）

**Switch Control**（设置 → 辅助功能 → 开关控制，用「屏幕」当开关）：

1. 登录 → 输入手机号 → 收验证码 → 登录：每一步都能扫到并激活。
2. 盲人首页：「重复当前状态」「预约新的陪跑」，以及有订单时的深蓝订单卡，都在扫描序列里。⚠️ **「求助」自 2026-09-16 起不在首页**（在「我的」tab 底部）；首页只剩 magic tap 这条通道，而**开关控制扫描扫不到手势** —— 这是首页改版留下的已知缺口。
3. 志愿者首页：派单面板能展开、能收起（这一条 2026-08-16 之前必然失败）。
4. 全程不出现「扫到了但激活没反应」的元素。

**盲文屏幕输入**（VoiceOver 打开 → 转子选「盲文屏幕输入」）：

1. 登录页手机号框：能输入 11 位数字并提交。`keyboardType = .numberPad` 下能否输入是
   这一条的核心疑点，**没验过之前不要写「支持」**。
2. 订单备注（`VoiceTextField`）、评价文本框（`TextEditor`）：能输入中文并提交。

结论回填到 `docs/review/` 的当期 review，不要只回在这里。

## 4. Blind Runner UI Rules

- Prefer one primary action per screen.
- Primary actions use clear text, high contrast, and large tap targets.
- Avoid dense tables on blind runner screens.
- Use confirmation dialogs for dangerous actions.
- Status pages must state current order state in plain language.
- Error messages must be shown visually and spoken with TTS.
- Blind-runner maps are auxiliary: current state, next action, and "重复当前状态" must appear before map content in visual and VoiceOver traversal order. The blind runner **home has carried no map since 2026-09-16**; the order status page still does, and there the decorative map is `accessibilityHidden` rather than reordered (`accessibilitySortPriority` is a no-op across stacking layers — see `docs/research/swiftui-voiceover-traversal-order-20260814.md`).
- Map-equivalent text must be available outside the map. If a demo fallback coordinate is used or the address cannot be resolved, the UI and speech must say so plainly.
- Raw latitude and longitude must not be normal user-facing text or normal VoiceOver output on blind-runner home, booking, or order status screens.

## 4a. Guided Booking Repeat Status

The blind-runner booking flow uses these repeat-status rules:

- Start point step: speak location source, selected address or unresolved/fallback state, and whether the user can keep the current location or search a 高德地点.
- Appointment step: speak the selected `DatePicker` time and whether it is at least 30 minutes in the future.
- Optional needs step: speak only filled optional fields; omit empty route notes, duration, pace, route preference, guide-dog flag, and special notes.
- Review step: speak start point, appointment time, filled optional needs, and any blocking reason before submission.
- Search result feedback announces result count and first place name, and result rows read place name/address only.

## 5. Speech Input

Use iOS native Speech framework for:

- Start location text description
- Destination / route description
- Remarks
- Volunteer service summary if useful

Rules:

- Do not build a global AI assistant.
- Do not parse natural-language time as a core feature.
- Appointment time remains `DatePicker`.
- If speech input fails, show an error and allow keyboard input.
- Request microphone and speech recognition permission only when the user starts voice input.
- Start-place search speech input automatically runs POI search after recognition finishes with non-empty text.
- While start-place recognition is active, expose the search action as "语音识别中" to VoiceOver and keep manual search disabled.
- Search result feedback must announce the result count and first place name; result rows read place name and address, not raw latitude/longitude.
- Every speech-input stop path must stop recording, deactivate the record session, restore `.playback` + `.spokenAudio`, and reactivate playback before stop/completion/search-result TTS. Playback follows the current system route and must not force the built-in speaker.
- If playback restoration fails, keep recognized text, POI search, visible errors, VoiceOver announcements, and keyboard fallback available; record diagnostics and do not retry in a speech loop.
- Real-device acceptance must cover manual stop, final recognition, silence timeout, recognition error, five consecutive sessions, and speaker/Bluetooth route changes.

## 6. Dangerous Actions

These actions require a second confirmation:

- Cancel order
- Delete an emergency contact
- Blind-runner one-tap SOS
- Volunteer complete service
- Logout

Emergency-contact and identity screens additionally require:

- Contact rows announce name, relationship when present, masked phone, primary state, and available actions. Never read the full phone number aloud or expose it through accessibility values.
- Delete is blocked, with a spoken explanation, when only one contact remains; deleting the current primary requires promoting another contact first.
- The identity-card number must never appear in TTS output, accessibility values after submission, logs, or test screenshots.

Emergency confirmation copy must be, verbatim:

> 是否确认进入求助状态？确认后，本次服务将标记为异常，系统会记录当前订单状态。

Cancelling that confirmation sends nothing at all.

Emergency UI rules:

- The SOS entry appears only on blind-runner UI while the canonical order status is `IN_PROGRESS`. It never appears on volunteer UI in any status.
- Without a fresh real GCJ-02 sample the request is not sent. The app must say so both visibly and audibly — "求助未发出：当前无法获取你的位置。请在设置中允许定位后重试，或直接拨打110。" — and never upload a mock or demo coordinate.
- Every non-submitted outcome (no location, network failure, 429 cooldown, 403 `NOT_ORDER_PARTICIPANT`, 400 `BAD_REQUEST`) leads with 未发出 and points at 110.
- **The app must never claim an emergency SMS was delivered or that a contact has been reached.** The backend pushes `EMERGENCY_CONTACT_NOTIFIED` synchronously inside the trigger transaction (`service/EmergencyService.java:370-373`) while the SMS is sent afterwards via `@TransactionalEventListener(AFTER_COMMIT)` + `@Async` (`service/EmergencyContactNotifier.java:60-62`), and a send failure is broadcast only to CS (`:126-135`), never corrected back to the blind runner. iOS therefore substitutes its own progressive-tense copy: "系统正在联系你的紧急联系人，尚未确认对方是否收到。若情况危急请立即拨打120或110。" The string 联系人已收到短信 must not appear anywhere as shipped copy.
- Auto-call, auto-SMS from the app, or real administrator notification would each require explicit user authorization, a backend contract, and compliance review.

## 7. Status Copy

Use short, direct Chinese copy.

Recommended status announcements:

- `PENDING_MATCH`: “订单提交成功，系统正在为你派单。”
- `PENDING_ACCEPT`: “志愿者已接单。请在{预约时间}前往或等待在出发地点：{出发地点}。志愿者出发后会继续通知你。”
- `DRIVER_EN_ROUTE`: “志愿者已出发，正在前往出发地点。”
- `DRIVER_ARRIVED`: “志愿者已到达约定地点。见面后，在订单页按「开始跑步」出发。”（订单页副标题另用“见面后，轻点下方开始跑步”——只有那一屏下方有按钮）
- `IN_PROGRESS`: “服务已开始，请注意安全。”
- `COMPLETED`: “服务已完成，感谢使用助盲跑。”
- `CANCELLED`: “本次预约已取消。”
- `NO_VOLUNTEER`: “没有匹配到志愿者，本次预约已取消，你可以重新发起一次。”
  （**终态**，不是等待中：后端派单彻底失败时订单已是 `NO_VOLUNTEER` + `cancelledBy=SYSTEM`。
  文案必须说出这一单已结束并给出出路，不得出现「稍后再试」这类暗示还能等的话 ——
  盲人被告知继续等一件已经结束的事，是事故不是措辞问题。
  钉在 `OrderStatusAndCancelTests.testNoVolunteerCopySaysTheOrderEndedInsteadOfAskingToKeepWaiting`。）

SOS copy is separate from order-status copy and is owned by `EmergencySafetyCopy` (`blindRun/Safety/SafetyModule.swift`). Every line is progressive-tense and ends with “若情况危急请立即拨打120或110。”:

- Accepted, `PENDING` / unknown: “求助已记录，系统正在处理。”
- `VOLUNTEER_NOTIFIED`: “求助已记录，正在通知同行志愿者确认情况。”
- `CONTACT_NOTIFIED`: “系统正在联系你的紧急联系人，尚未确认对方是否收到。”
- Not sent, no location: “求助未发出：当前无法获取你的位置。请在设置中允许定位后重试，或直接拨打110。”

“重复当前状态” speaks the canonical order status first and then appends the latest SOS line — it never replaces the order status with the SOS line.

Lifecycle `APP_NOTIFICATION` text from backend templates should not be spoken directly while an active order is present. A validated structured status event should immediately use local order-status copy; REST detail/polling remains the fallback when an event is missed. Recently applied terminal-state semantics remain suppressed for 30 seconds after the active order is removed so a parallel template cannot announce the same completion twice. Volunteer distance copy should use "距出发地点约 X" and be calculated from the latest volunteer location to the order start coordinate.

Important blind-runner TTS should also post a VoiceOver announcement for users who rely on VoiceOver feedback. This includes search state, search results, errors, selected place, and "重复当前状态".

### 前台实时通知

- 共享前台 banner 的可见正文、合并 VoiceOver label 与 TTS 必须语义等价；不得把原始 payload、经纬度、内部去重 key 或模板占位符读给用户。
- `HIGH` 到达时立即停止/替换 `NORMAL` 的当前呈现；被抢占的普通通知可稍后继续。两个不同安全 `messageId` 即使文案相同也各播报一次。
- 关联且合法的 `ORDER_STATUS_CHANGED` 必须立即用客户端本地固定文案播报一次，不直接采用服务端 `ttsText`；相同 UUID 重发不得再次播报。
- 活动订单的生命周期 `APP_NOTIFICATION` 必须抑制直接 TTS；状态事件先到时，终态清除活动订单后的 30 秒内仍按目标状态语义抑制并行模板通知。REST 详情与五秒轮询只作为漏事件/断线降级播报来源。
- 跨页面通知由根视图呈现；页面导航、sheet 或订单页未挂载不能成为丢失通知的原因。

## 8. Volunteer Accessibility

Volunteer UI should still be accessible, but it may be denser than blind runner UI:

- Availability switch must expose on/off state.
- Available order cells must read nickname, start location, appointment time, and distance.
- Contact phone appears only after accepting an order.
- Action buttons must reflect disabled states when volunteer is unavailable or not approved.
- Volunteer dispatch and service maps should not expose raw coordinate readouts as normal text.

## 9. Acceptance Checklist

- Blind runner happy path can be completed with VoiceOver enabled.
- All required TTS nodes are spoken once at the correct status change.
- “重复当前状态” repeats the latest meaningful state.
- Location denial blocks booking and volunteer distance-based accepting.
- Dangerous actions show confirmation before backend mutation.
- Text and controls remain readable in light and dark mode.
- Foreground HIGH/NORMAL priority, lifecycle exactly-once speech, and navigation-independent delivery pass UI/accessibility tests.

## 10. Out of Scope

AI assistant, natural-language time parsing, automatic calls, automatic SMS, real administrator notification, route navigation, public real-time track sharing, fall detection, and geofencing are roadmap capabilities. Order-participant live peer markers and completed blind-track summaries are approved only under `enable-live-escort-location-and-track-summary`.
## 会话与账户操作无障碍要求

- 会话恢复必须提供可读的进度状态。
- 注销和删除的确认按钮需提供 VoiceOver 标签、提示、进行中状态及错误公告，并在请求中禁止重复提交。
- 429 提示必须朗读服务端消息和可重试时间；验证码按钮的可用状态应随权威倒计时更新。
- 退出登录无论服务端成败都回到登录页，不朗读「已撤销」之类无法确认的结论；账户删除成功或失败不得产生歧义。

## 实时同行与轨迹无障碍

- 同行 marker 只读“志愿者位置已更新”或“盲人跑者位置已更新”，不得朗读经纬度；超过 15 秒读“同行位置暂时不可用”。
- 后台定位开始、权限失效、设备位置过期和网络间断必须有可见文字与一次性 TTS，恢复时不得重复刷屏。
- `ESCORT_DISTANCE_ALERT` 与 `ESCORT_SIGNAL_LOST` 使用服务端安全文案，按 `messageId` 去重并作为 HIGH 抢占；不得说“已报警”或“救援已派出”。
- 完成总结先读“本次路线”及可用里程、时长、平均配速，再到辅助地图；“重复当前状态”必须复述相同摘要。
