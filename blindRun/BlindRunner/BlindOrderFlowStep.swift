import Foundation

// MARK: - 四步骨架

/// 设计稿 `design-reference/order-flow/` 的四个步骤：匹配 → 约好 → 出发 → 汇合。
///
/// **它不是订单状态的别名。** 后端有 11 个状态（客户端 12 个，含 `.unknown`），
/// 而这一屏只有 4 格。映射在 `RunOrderStatus.blindOrderFlowStep` 上，写成穷举 switch。
enum BlindOrderFlowStep: Int, CaseIterable, Equatable {
    case matching = 0
    case booked = 1
    case departed = 2
    case metUp = 3

    /// 进度条上那四个字。顺序即 `allCases`。
    var title: String {
        switch self {
        case .matching: return "匹配"
        case .booked: return "约好"
        case .departed: return "出发"
        case .metUp: return "汇合"
        }
    }

    static var allTitles: [String] { allCases.map(\.title) }
}

extension RunOrderStatus {
    /// 这一态落在四步骨架的哪一格。`nil` = **不走这个骨架**。
    ///
    /// 走不走骨架的判据与 `blindRunnerRoute` 对齐：`.tracking` 那七态走，`COMPLETED`
    /// 自 2026-09-17 起也走（设计稿 ④ 是同一张卡的第四幕），其余终态走只读终态卡。**刻意不复用
    /// `blindRunnerRoute` 直接派生** —— 那个枚举回答的是「去哪一页」，这个回答的是
    /// 「在这一页的第几格」，两个问题同源但不同步：后端加状态时两处都要各做一次决策。
    ///
    /// 穷举 switch 而不是集合字面量：集合会把新状态默默判成 `nil`，
    /// 而那表现为「订单页整屏空白」—— 对盲人端「点了没反应」就是事故（`AGENTS.md` §硬约束）。
    var blindOrderFlowStep: BlindOrderFlowStep? {
        switch self {
        // `PENDING_INTRO_CALL` 归**匹配**格：这一态后端 `order.volunteer` 恒为 null，
        // 还没有志愿者接单（`AGENTS.md` §5）。进度条上显示成「约好」会是假信息。
        // 通话本身在 `BlindIntroCallView` 全屏里，这一页只是它的底稿。
        case .pendingMatch, .pendingIntroCall, .rematching:
            return .matching
        // `SCHEDULED_CONFIRMED` 与 `PENDING_ACCEPT` 同格：对盲人这两态的事实都是
        // **人已经定了**（`displayName` 分别是「已约好」「待出发」），区别只在志愿者
        // 临期确认那一下 —— 那是后端的内部机制，不该在进度条上占一格。
        case .scheduledConfirmed, .pendingAccept:
            return .booked
        case .driverEnRoute:
            return .departed
        // `IN_PROGRESS` 与 `DRIVER_ARRIVED` **同一格**。跑起来之后进度条整条折叠收起
        // （换成一行「陪跑中 · 张伟」），所以这一态在屏幕上并不显示「第 4 步」——
        // 但它仍然要走这个骨架：设计的核心结论就是「跑步中不是新页面，而是订单页原地变形」。
        //
        // 🔴 **跳页会让 VoiceOver 焦点回到屏幕顶部**，视障跑者每次都要从头找；
        // 原地变形让焦点留在原处，只播报变化。2026-09-16 之前这里返回 `nil`、
        // 由一个独立的深底执行屏接管，那正是这次要消掉的跳页。
        // `COMPLETED` 2026-09-17 起也落这一格（设计稿 ④）。它与 `IN_PROGRESS` 是**同一屏的
        // 两幕**：陪跑员长按 2 秒结束之后，顶行由「陪跑中 · 张伟」换成「已完成 · 张伟」、
        // 三个数字停在终值，别的什么都不动 —— 所以它必须跟跑步中同格，否则完成那一刻
        // 整屏从骨架换成只读列表，**VoiceOver 焦点又被打回屏幕顶部**，正是阶段 1 消掉的那次跳页。
        case .driverArrived, .inProgress, .completed:
            return .metUp
        // 其余终态走只读终态卡，不是四步骨架。
        case .cancelled, .noVolunteer:
            return nil
        // 落 `nil` ⇒ 退回改版前那条只读滚动列表（`blindRunnerRoute` 把 `.unknown`
        // 也归到 `.tracking` 的只读落点）。**不要让它落进 `.matching`**：
        // 「我不认识后端给的状态」和「正在匹配」是两件事，把未知态画成匹配中
        // 会让盲人以为系统在替他找人。
        case .unknown:
            return nil
        }
    }
}

// MARK: - A 组四屏的相位

/// ① 汇合 → ② 倒计时 → ③ 跑步中 → ④ 已完成，**同一页面原地变形**。
///
/// 它不是订单状态的别名，也不与 `BlindOrderFlowStep` 重合：
/// - `step` 回答「四格进度条走到第几格」，匹配 / 约好 / 出发三态只有这一个维度；
/// - `phase` 回答「这一格里正在演哪一幕」，只有汇合那一格有四幕。
///
/// 倒计时是**纯本地**的三秒，后端没有对应状态 —— 所以它只能是一个额外维度，
/// 不能塞进 `RunOrderStatus`。
enum BlindRunPhase: Equatable {
    /// 还没开跑：四步骨架原样（含 ① 汇合）。
    case beforeRun
    /// 倒计时那三秒。进度条、信息卡、按钮位置**全部不动**，只换视觉区与文案。
    case countdown(Int)
    /// 跑步中：进度条折叠成一行，信息卡移除，主体换成三个数字。
    case running
    /// 已完成（设计稿 ④）：与跑步中同一张卡，顶行换成「已完成 · 张伟」、
    /// 数字停在终值、下面多一行「陪跑员 张伟」，主按钮原位换成「完成」。
    case finished

    /// 🔴 **语义严格是「跑步中那一幕」，不含已完成。** 返回箭头、导航栏那枚
    /// 「重复当前状态」、倒计时三处分流都读它：项目负责人 2026-09-16 决策 2 要求
    /// ①②④ 三屏都有那枚图标、只有 ③ 收起（③ 由主按钮「播报当前数据」承担），
    /// 把已完成并进来就等于 ④ 丢掉它。
    var isRunning: Bool { self == .running }

    /// 用「顶行 + 三个数字」那张卡，而不是「进度条 + 视觉区 + 信息卡」。
    ///
    /// 跑步中与已完成共用它：两幕的骨架逐像素相同，差别只在顶行那句话、配速标签
    /// （「配速」/「平均配速」）、多出来的陪跑员行与主按钮。
    var showsRunCard: Bool { self == .running || self == .finished }
}

/// 倒计时的节拍参数。**一个字面量都不许写进视图** —— 「几拍、每拍多久」是行为规格，
/// 散进视图之后就只能靠真机秒表才能核对。
enum BlindRunCountdown {
    /// 三拍，每拍一秒（设计稿 §2）。倒着念，所以顺序就是播报顺序。
    static let beats = [3, 2, 1]
    static let beatInterval: TimeInterval = 1
    /// 每拍数字从 1.25 倍回弹到 1 倍。
    static let bounceScale: CGFloat = 1.25
    static let bounceResponse: Double = 0.26

    /// 三拍走完的总时长。给用例与 `.task` 的超时用，别在别处再乘一遍。
    static var totalDuration: TimeInterval { beatInterval * Double(beats.count) }
}

/// 这四屏上的文案。**不在视图里写中文字面量** —— 同一句话散在视图与用例两处必然漂开，
/// 而「按钮上的字改了而播报没改」在屏幕上没有任何症状。
enum BlindRunCopy {
    /// 顶行不用 `RunOrderStatus.displayName`（那是「进行中」）。设计稿要的是「陪跑中」，
    /// 而 `displayName` 被订单列表、首页卡片、历史页共用，为这一处改它会波及全仓。
    static let partnerHeadlinePrefix = "陪跑中"
    static func partnerHeadline(name: String) -> String { "\(partnerHeadlinePrefix) · \(name)" }

    /// ④ 的顶行。同样不用 `displayName`（那是「已完成」三个字加上别处共用的语境）——
    /// 这一行要的是「和谁跑完的」，姓名是它的一半。
    static let finishedHeadlinePrefix = "已完成"
    static func finishedHeadline(name: String) -> String { "\(finishedHeadlinePrefix) · \(name)" }

    /// ④ 卡片底部那一行。标签与信息卡里的陪跑员行同一个词，抽常量是为了让
    /// 两处（那一行、这一行）改一处就够。
    static let partnerSummaryLabel = "陪跑员"

    /// ④ 的主按钮。**原位只换文字，不换图标**（稿上这一枚是纯文字）。
    static let finishedButtonTitle = "完成"
    static let finishedButtonHint = "返回首页"

    /// ① 汇合的主按钮（设计稿状态清单 §1）。与陪跑员端 `VolunteerOrderFlowCopy.startRun` 同一个词：
    /// 两人站在一起时会互相说「你按开始跑步」，两端叫法不同就对不上。
    static let startRunButtonTitle = "开始跑步"
    /// ① 汇合的副标题。设计稿原句前加了「先核对对方姓氏」（#660 B-15）。「轻点下方」只在订单页成立，所以它不进
    /// `RunOrderStatus.blindRunnerDescription` —— 那一句首页与语音状态查询也在用。
    static let metUpSubtitle = "按开始前，先核对对方姓氏。见面后，轻点下方开始跑步"
    /// 按下去不能撤回（倒计时那三秒按钮不可点），所以提示要先说清会发生什么。
    static let startRunHint = "按下后倒数三秒开始，陪跑员那边会同时开始"
    /// 按下「开始跑步」那一刻播的一句。成功之前可能要等网络，这一句让人知道按到了。
    static let startingAnnouncement = "正在开始跑步。"
    /// 还没到 `earliestServiceStartAt` 时的副标题与读屏提示。
    static func metUpLockedSubtitle(opensAt: String) -> String { "按开始前，先核对对方姓氏。见面后，\(opensAt) 起可以开始跑步" }
    static func startRunLockedHint(opensAt: String) -> String { "\(opensAt) 起可以按" }
    static let startRunFailed = "跑步开始失败，请再按一次。"

    static let countdownTitle = "准备开始"
    static let countdownSubtitle = "握好引导绳"
    static let countdownButtonTitle = "准备中"
    /// 倒计时走完那一刻播的那一句（设计稿 §3「播报文案」第一条）。
    /// 它与状态推进时那句「陪跑服务已开始」**不是重复**：那句说的是「后端已经开始计时」，
    /// 这句说的是「你现在可以迈腿了」，中间隔着三秒。
    static let runStartedAnnouncement = "开始跑步"

    /// 顶行右侧的定位新鲜度。措辞是「信号弱」不是「定位失败」：权限正常但在室内 /
    /// 高楼间拿不到定位是常态，说成失败会把人支去翻设置解决一个不存在的问题。
    static let locationFresh = "定位正常"
    static let locationStale = "定位信号弱"

    static let announceStatsButtonTitle = "播报当前数据"
    static let announceStatsHint = "播报里程、时长和配速"

    static let distanceLabel = "里程（公里）"
    static let distanceSpokenLabel = "里程"
    static let durationLabel = "时长"
    static let paceLabel = "配速"
    /// ④ 把配速标签换成这个（设计稿 §4 逐字：「配速标签由『配速』改为『平均配速』」）。
    /// 跑动中那个数其实也是均值，但跑步中说「平均」会让人以为还有个「当前配速」——
    /// 跑完之后没有这层歧义，而「平均」在总结里是有信息的。
    static let averagePaceLabel = "平均配速"

    /// 配速标签的唯一判据。视图侧按相位问、播报侧按订单状态问（两者等价：
    /// `.finished` ⟺ `COMPLETED`），但「哪一屏用哪个词」只写在这一处 ——
    /// 屏幕上写「配速」而「重复当前状态」念「平均配速」这种漂移，
    /// 在屏幕上没有任何症状，只有拿耳朵对着屏幕才听得出来。
    static func metricPaceLabel(isFinished: Bool) -> String {
        isFinished ? averagePaceLabel : paceLabel
    }

    /// 陪跑员结束那一刻**唯一**那一句（设计稿 §4「播报文案」）。
    ///
    /// 🔴 里程拿不到时整个子句去掉，不留「共跑 -- 公里」也不念「正在获取」——
    /// 这一句是「这件事结束了」的通知，不是一块可以稍后补全的数据面；
    /// 编一个数字给看不见屏幕的人，比不给更糟（同 `BlindOrderFlowPresentation` 不编 ETA）。
    static func runFinishedAnnouncement(name: String, distanceText: String?) -> String {
        let head = "\(name)结束了本次陪跑"
        guard let distanceText else { return head + "。" }
        return head + "，共跑 \(distanceText)。"
    }
}

// MARK: - 一屏的全部可渲染内容

/// 订单页四态那一屏要显示的东西，**全部**。
///
/// 做成纯值类型而不是散在 view 里的一堆计算属性，理由有三条，第三条最重要：
///
/// 1. 视图只按它渲染，不再自己判状态 —— 设计稿要求「页面骨架固定，状态变化只换内容」，
///    而骨架固定的前提是内容由一处算出来。
/// 2. 它能被单测穷举（`BlindOrderFlowPresentationTests`）。这一屏的错误形态全是**静默**的：
///    文案说错一态、按钮在不该出现的态出现，屏幕上都不会报错。
/// 3. 🔴 **文案一律取既有的常量，这个类型不新造一句话。** `blindRunnerDescription`
///    每一条上都记着不许说的东西 —— 通话态不提「第几位」（无声拒绝）、远期预约不提
///    临期闸门、不写具体提前量（那是后端配置，写死就是编一个数字念给盲人听）。
///    设计稿的副标题恰好违反最后一条（它写「请提前 10 分钟到达」），所以这里用既有文案。
struct BlindOrderFlowPresentation: Equatable {
    let step: BlindOrderFlowStep
    /// ①②③ 里的哪一幕。四格骨架的前三格恒为 `.beforeRun`。
    let phase: BlindRunPhase
    /// 视觉区画什么。纯装饰，对读屏隐藏。
    let visual: Visual
    /// 34pt 的状态标题。跑步中这一幕它是顶行那句「陪跑中 · 张伟」。
    let title: String
    /// 状态副标题。跑步中这一幕**是空串** —— 那一屏的信息全在三个数字里。
    let subtitle: String
    /// 信息列表最后一行的文案。
    let lastRowTitle: String
    /// 底部主按钮。`nil` = 这一态没有主动作（设计稿的匹配态就是空的）。
    let primaryAction: PrimaryAction?
    /// 副标题下方那行警示。**只在异常时出现**，正常状态恒为 `nil` ——
    /// 设计稿明确不要「定位正常」这类反向提示。
    let warning: String?
    /// 汇合页主按钮下面那枚「打电话给<陪跑员>」的标题。`nil` = 不出现。
    ///
    /// 2026-10-13 负责人要求加回（定稿 v6，OpenSpec `unify-order-progress-rope`）：汇合时
    /// 一屏只有一个主按钮「开始跑步」，打电话原先藏在「遇到问题」→ 求助与安全中心里 ——
    /// 而人到了却找不到对方，正是这一刻最可能要打的电话。它不抢主按钮的位置，是第二个版位。
    /// 判据与约好态的主按钮相同：**拼得出 `tel:` URL** 才给（掩码串会被 `telURL` 拦掉）。
    var callTitle: String? = nil
    /// 汇合页信息卡里那一行「取消本单」（后端 #682）。`nil` = 不出现。
    ///
    /// 只在跑步前那一幕给：倒计时那三秒订单已是 `IN_PROGRESS`，那一态跑者不能取消。
    var arrivalCancel: BlindArrivalCancelGate? = nil

    enum Visual: Equatable {
        /// 匹配态：雷达。
        case radar
        /// 约好态：头像。
        case avatar
        /// 出发态：头像 + 外圈进度环。
        case avatarWithProgressRing
        /// 汇合态：头像 + 右下角绿色对勾。
        case avatarWithSuccessBadge
        /// 倒计时：头像圆**原位**变品牌蓝实心底 + 白色数字。对勾徽标同时消失
        /// （设计稿 ② 那一屏没有徽标）—— 它说的是「已汇合」，而这一刻已经在说下一件事了。
        case countdown(Int)
        /// 跑步中：视觉区整个让位给三个数字，只留顶行那枚 ⌀28 小头像。
        case runMetrics
    }

    enum PrimaryAction: Equatable {
        /// 打电话给陪跑员。`title` 恒为「打电话给陪跑员」，不带姓（#971）。
        case callVolunteer(title: String)
        /// 进通话磨合页。**不复用 `callVolunteer`** —— 那个按下去立刻弹系统拨号确认，
        /// 这个只是打开一个页面。对看不见屏幕的人，两件事听起来一样就等于随时可能误拨
        /// （`BlindOrderStatusView.introCallEntrySection` 记着同一条）。
        case openIntroCall(title: String)
        /// 继续等待。只在 `REMATCHING` 出现 —— 项目负责人 2026-09-16 拍板：
        /// `PENDING_MATCH` 删掉（后端 `handleMatchTimeout` 每轮超时自己就把窗口往后推，
        /// 客户端一次不调订单寿命相同），而 `REMATCHING` 那一侧是**真延长**
        /// （后端 N62 把 `rematchNotifyAt` 计进了 `dispatchDeadline`），删了只剩一个
        /// 30 分钟窗口就转 `NO_VOLUNTEER` 终态，而重新下单又要求 ≥30 分钟提前量。
        case keepWaiting(title: String)
        /// 汇合态：开始跑步。调 `POST /start-service`，盲人按下 = 同意 + 开始（后端 #346）。
        case startRun
        /// 汇合态但还没到 `earliestServiceStartAt`：同一个按钮、同一个位置，不可按，
        /// 读屏提示说几点可以按（`opensAt` 是「9:45」这样的钟点）。契约原话「按钮该置灰、到点再亮」——
        /// 不锁的话盲人按下只会听到一句「还没到时间」，而那句话说不出还要等多久。
        case startRunLocked(opensAt: String)
        /// 倒计时那三秒，以及按下「开始跑步」后请求在途那一段（`isStartingRun`）。
        /// **位置不动、只换文字**，且不可点。
        case preparing
        /// 跑步中的主按钮。按下去播里程 / 时长 / 配速。
        ///
        /// 🚩 它同时**承担了「重复当前状态」**（项目负责人 2026-09-16 决策 2）：
        /// 那枚导航栏图标在这一屏收起，因为按下这个按钮播的就是状态 + 三个数字
        /// （`BlindOrderStatusViewModel.repeatStatus`，一个函数两处入口）。
        /// 两枚按钮播同一段话，对看不见屏幕的人只是多一次误触面。
        case announceStats
        /// ④ 的主按钮：返回首页。
        ///
        /// **不叫 `.finishOrder`，因为它不结束订单** —— 这一枚按下去只是离开这一页，订单早已是 `COMPLETED`。
        /// 跑者能结束订单的唯一入口是求助中心的「陪跑员联系不上，结束本次陪跑」（后端 #346，
        /// 陪跑员掉线 5 分钟后放行），见 `BlindRunnerFinish.swift`。
        case done

        var title: String {
            switch self {
            case .callVolunteer(let title), .openIntroCall(let title), .keepWaiting(let title):
                return title
            case .startRun, .startRunLocked: return BlindRunCopy.startRunButtonTitle
            case .preparing: return BlindRunCopy.countdownButtonTitle
            case .announceStats: return BlindRunCopy.announceStatsButtonTitle
            case .done: return BlindRunCopy.finishedButtonTitle
            }
        }

        /// SF Symbol。设计稿的主按钮带图标（电话 / 跑步 / 喇叭）。
        /// **一律 SF Symbols**，不移植 HTML 原型里那些手绘 SVG 占位图。
        var systemImage: String? {
            switch self {
            case .callVolunteer: return "phone.fill"
            case .openIntroCall: return "phone.bubble.left.fill"
            case .keepWaiting: return nil
            case .startRun, .startRunLocked: return "figure.run"
            // 倒计时那三秒刻意**不给图标**：换图标会让按钮内容宽度变一次，
            // 而这一屏的全部承诺是「主按钮位置一格不动」。
            case .preparing: return nil
            case .announceStats: return "speaker.wave.2.fill"
            // 稿上 ④ 这一枚是纯文字。给它配个图标会让按钮内容宽度再变一次，
            // 而这一屏从 ① 到 ④ 的全部承诺是「主按钮位置一格不动」。
            case .done: return nil
            }
        }

        /// `false` ⇒ 视图走 `.disabled()`，读屏会念「变暗」。
        var isEnabled: Bool {
            switch self {
            case .preparing, .startRunLocked: return false
            default: return true
            }
        }
    }

    /// 从订单算出这一屏。`nil` = 这一态不走四步骨架。
    ///
    /// - Parameters:
    ///   - distanceText: 志愿者到出发地点的距离文案，取自
    ///     `BlindOrderStatusViewModel.volunteerDistanceToStartText`。
    ///     **刻意从外面传进来而不是在这里算** —— 它依赖 WebSocket 推来的对端坐标与
    ///     新鲜度判定，那是 view model 的活；在这里算会让这个纯类型需要一个时钟和一条网络。
    ///   - canKeepWaiting: 延长次数还没用尽。同样来自 view model（上限由后端 409 告知）。
    ///   - countdown: 本地倒计时还剩第几拍；`nil` = 不在倒计时。
    ///     **相位由它 + 订单状态共同派生，不从外面整个传进来** —— 传一个完整的 `phase`
    ///     等于允许调用方传出「订单还在 `DRIVER_ARRIVED` 而相位已经是 `.running`」这种
    ///     不存在的组合，而那会渲染出一屏没有数据来源的三个数字。
    ///   - isStartingRun: 汇合态按下「开始跑步」后请求在途。来自 view model，理由同 `countdown`。
    ///   - now: 算「已等待」用。走参数是为了让跨小时那条边界能被单测钉住。
    static func make(
        order: OrderDetailResponse,
        distanceText: String?,
        canKeepWaiting: Bool,
        locationWarning: String? = nil,
        countdown: Int? = nil,
        isStartingRun: Bool = false,
        now: Date = Date()
    ) -> BlindOrderFlowPresentation? {
        guard let step = order.status.blindOrderFlowStep else { return nil }

        let name = order.volunteerNameForSpeech
        let hasVolunteerName = order.volunteerName?.nilIfBlank != nil
        let phase = phase(order: order, countdown: countdown)

        switch phase {
        case .countdown(let beat):
            // 进度条、信息卡、按钮位置全部不动 —— 所以除了这四项，其余一律沿用汇合那一屏。
            return BlindOrderFlowPresentation(
                step: step,
                phase: phase,
                visual: .countdown(beat),
                title: BlindRunCopy.countdownTitle,
                subtitle: BlindRunCopy.countdownSubtitle,
                lastRowTitle: lastRowTitle(order: order),
                primaryAction: .preparing,
                warning: locationWarning,
                // 汇合那一屏的第二个版位在这三秒里**留着**：它一消失，「求助与安全」就往下跳一格，
                // 而视障用户靠位置记忆按钮。
                callTitle: dialableCallTitle(order: order)
            )
        case .running:
            return BlindOrderFlowPresentation(
                step: step,
                phase: phase,
                visual: .runMetrics,
                title: BlindRunCopy.partnerHeadline(name: name),
                // 副标题空串：这一屏没有第二行状态文字。合成读屏标签时要跳过空串，不念出一个多余的句号。
                subtitle: "",
                // 信息卡整块不渲染，所以这一项在这一幕没有落点；给汇合那一态同样的值，
                // 让「倒计时中途被打断退回去」时不会闪一下别的字。
                lastRowTitle: lastRowTitle(order: order),
                primaryAction: .announceStats,
                warning: locationWarning
            )
        case .finished:
            return BlindOrderFlowPresentation(
                step: step,
                phase: phase,
                visual: .runMetrics,
                title: BlindRunCopy.finishedHeadline(name: name),
                // 同跑步中：这一屏的信息全在三个数字里，没有第二行状态文字。
                subtitle: "",
                lastRowTitle: lastRowTitle(order: order),
                primaryAction: .done,
                // 🔴 跑完之后**不再显示定位新鲜度**（视图侧也不渲染那枚徽标）：
                // 「定位信号弱」在这一刻没有任何可执行的动作，而它会占掉读屏一站。
                // `locationWarning` 在这一态本来也恒为 nil（只有 `offersVolunteerDistanceToStart`
                // 那两态非空），显式传 nil 是为了让「将来有人给终态加了别的 warning」时
                // 这里仍然是干净的，而不是靠另一个类型的取值范围兜住。
                warning: nil
            )
        case .beforeRun:
            return BlindOrderFlowPresentation(
                step: step,
                phase: phase,
                visual: visual(for: step),
                title: title(order: order, step: step, name: name, hasVolunteerName: hasVolunteerName),
                subtitle: subtitle(order: order, distanceText: distanceText, now: now),
                lastRowTitle: lastRowTitle(order: order),
                primaryAction: primaryAction(
                    order: order, name: name, canKeepWaiting: canKeepWaiting, isStartingRun: isStartingRun, now: now
                ),
                warning: locationWarning,
                callTitle: metUpCallTitle(order: order),
                arrivalCancel: BlindArrivalCancelGate.resolve(order: order, now: now)
            )
        }
    }

    /// 跑步前只在汇合（`DRIVER_ARRIVED`）给。倒计时那三秒另走 `make` 的 `.countdown` 分支，同样给。
    private static func metUpCallTitle(order: OrderDetailResponse) -> String? {
        guard order.status.canStartService else { return nil }
        return dialableCallTitle(order: order)
    }

    private static func dialableCallTitle(order: OrderDetailResponse) -> String? {
        guard EmergencyDialer.telURL(for: order.volunteerPhone?.nilIfBlank) != nil else { return nil }
        return "打电话给陪跑员" // 按钮用角色不带姓（#971）
    }

    /// 相位 = 订单状态 + 本地倒计时。
    ///
    /// 倒计时只在 `IN_PROGRESS` 有意义：它是**任一端按下开始之后**那三秒
    /// （挂在状态转移上，见 `BlindOrderStatusViewModel.startRunCountdown`），
    /// 所以状态已经推过来了、三个数字也已经开始有值了，只是还没上屏。
    /// 别的状态下即使外面传了 `countdown` 也一律忽略 —— 在「正在匹配」那一屏上倒数三秒
    /// 是在向盲人承诺一件不会发生的事。
    private static func phase(order: OrderDetailResponse, countdown: Int?) -> BlindRunPhase {
        // 已完成先判：这一态即使外面还攥着一个没清掉的 `countdown`（志愿者点开始之后
        // 三秒内就结束了这种极端时序），也绝不能再倒数 —— 那是在对已经结束的事倒计时。
        if order.status == .completed { return .finished }
        guard order.status == .inProgress else { return .beforeRun }
        if let countdown { return .countdown(countdown) }
        return .running
    }

    private static func visual(for step: BlindOrderFlowStep) -> Visual {
        switch step {
        case .matching: return .radar
        case .booked: return .avatar
        case .departed: return .avatarWithProgressRing
        case .metUp: return .avatarWithSuccessBadge
        }
    }

    private static func title(
        order: OrderDetailResponse,
        step: BlindOrderFlowStep,
        name: String,
        hasVolunteerName: Bool
    ) -> String {
        switch step {
        case .matching:
            // 通话磨合态单独说，否则「正在匹配陪跑员」与状态卡念的
            // 「有位志愿者想陪你跑」自相矛盾。
            if order.status == .pendingIntroCall { return "有位陪跑员想陪你跑" }
            if order.status == .rematching { return order.blindRunnerRematchingTitle }
            return "正在匹配陪跑员"
        case .booked:
            // 设计稿这一格是那行大字时间。拿不到时间就退回状态名 ——
            // 不摆占位时间，理由同首页深蓝卡。
            return order.blindRunnerShortStartText() ?? order.status.displayName
        case .departed:
            // ⚠️ **设计稿这里是「8 分钟后到」，做不出来。** 全仓与后端契约都没有 ETA
            // （`etaMinutes` / `estimatedArrival` 在 `api_spec.yaml` 命中 0），
            // 而 `VoiceStatusQuery.swift:21` 逐字写着「只念直线距离，**不做 ETA / 路线规划**」。
            // 编一个到达时间给正在集合点等人的盲人，比不给更糟。距离进副标题。
            return hasVolunteerName ? "\(name)正在赶来" : "陪跑员正在赶来"
        case .metUp:
            return hasVolunteerName ? "\(name)已到达" : "陪跑员已到达"
        }
    }

    /// 副标题 = 既有的状态说明 + 这一态那个会变的数字。
    ///
    /// 「已等待」与距离的状态集互不相交（`offersWaitedDuration` / `offersVolunteerDistanceToStart`
    /// 各自的注释里有理由），所以任何时刻最多追加一个数。
    private static func subtitle(
        order: OrderDetailResponse,
        distanceText: String?,
        now: Date
    ) -> String {
        // 汇合态在订单页上用设计稿那句带位置的话（`BlindRunCopy.metUpSubtitle`）：
        // 这一屏下方就是「开始跑步」。通用那句（`blindRunnerDescription`）不说位置，
        // 因为首页与语音状态查询也在用它。
        let description: String
        if order.status == .driverArrived {
            description = startRunOpensAt(order: order, now: now).map(BlindRunCopy.metUpLockedSubtitle(opensAt:))
                ?? BlindRunCopy.metUpSubtitle
        } else if order.status == .pendingMatch, let window = order.flexibleMatchingDescription {
            description = window  // 时段单（#806）：说清时段、想几点，以及下一步是先通电话
        } else {
            description = order.blindRunnerFlowDescription  // 约好时多一句带绳提醒（#660 V-8）
        }
        var parts = [description]
        if let waited = order.blindRunnerWaitedText(now: now) {
            parts.append(waited)
        }
        if order.status.offersVolunteerDistanceToStart, let distanceText {
            parts.append(distanceText)
        }
        // 换行而不是全角空格：副标题居中排版，空格正好落在行中间，看起来像一句话断成两截
        // （2026-10-05 真机截图「出发地点。     距出发地点约 6.4 公里」）。读屏标签里的换行只是一次停顿。
        return parts.joined(separator: "\n")
    }

    /// 信息列表最后一行。
    ///
    /// 🔴 **设计稿在出发态写的是「修改或取消预约」，两处都不成立**：
    /// ① 盲人在 `DRIVER_EN_ROUTE` **不能取消**（`AGENTS.md` §5，后端会拒）；`DRIVER_ARRIVED`
    ///    只在后端给的时刻之后能取消，那个入口是**另一行**（`arrivalCancel`），不占这一行 ——
    ///    这一行在汇合态仍是「遇到问题」，置灰它会让到点前那条去求助中心的路一起消失；
    /// ② 后端**没有任何改单端点**（`/api/orders` 下 `put`/`patch` 命中 0）——
    ///    「修改」这个词承诺了一个不存在的功能。
    /// 所以：能取消的态说「取消」，不能取消的态说「遇到问题」。
    private static func lastRowTitle(order: OrderDetailResponse) -> String {
        guard order.status.canBlindRunnerCancel else { return "遇到问题" }
        // 匹配态说「取消匹配」（设计稿原文），其余说「取消预约」——
        // 前者此刻取消的是一次派单，后者取消的是一个已经定下来的约定。
        return order.status.blindOrderFlowStep == .matching ? "取消匹配" : "取消预约"
    }

    /// 还没到 `earliestServiceStartAt` 就返回那个钟点（「9:45」），否则 `nil`。
    /// 字段缺失或解析不出时返回 `nil` —— 不锁按钮，由后端判（按下去最多听到一句「还没到时间」）。
    /// 到点之后靠订单页每 5 秒一次的轮询重算，所以按钮最多晚 5 秒亮起。
    private static func startRunOpensAt(order: OrderDetailResponse, now: Date) -> String? {
        guard let earliest = order.earliestServiceStartAt?.nilIfBlank?.backendTimestamp, now < earliest else {
            return nil
        }
        return DateFormatter.aidRunDisplayClock.string(from: earliest)
    }

    private static func primaryAction(
        order: OrderDetailResponse,
        name: String,
        canKeepWaiting: Bool,
        isStartingRun: Bool,
        now: Date
    ) -> PrimaryAction? {
        // 通话磨合最优先：那一态唯一该做的事就是打这通电话。
        if order.status == .pendingIntroCall {
            return .openIntroCall(title: IntroCallCopy.blindEntryButtonTitle)
        }
        // 汇合态：开始跑步（设计稿状态清单 §1；v3「双方都能按，先按的生效」）。
        // 判在打电话前面：这一态仍有号码可拨，但一屏只有一个主按钮，而这一刻该做的事是开始。
        // 打电话没有消失 —— 「遇到问题」打开的求助与安全中心里有「联系陪跑员」。
        // 不依赖号码，所以号码为 null 时版位也不再空着（`BlindRunPhaseTests` 记过的缺口）。
        // 请求在途时原位换成不可点的「准备中」（与倒计时那三秒同一个样子）：
        // 不变灰的话，慢网络下再按会被静默吞掉 —— 对盲人端那就是「点了没反应」。
        if order.status.canStartService {
            if isStartingRun { return .preparing }
            if let opensAt = startRunOpensAt(order: order, now: now) { return .startRunLocked(opensAt: opensAt) }
            return .startRun
        }
        // 判据是「拼不拼得出 tel: URL」而不是「字符串非空」：掩码串 `138****1234`
        // 会被 `telURL` 的掩码闸拦掉（不拦则拼成 `tel://1381234`，一个可能真打给别人的号码）。
        if order.status.offersVolunteerCall,
           EmergencyDialer.telURL(for: order.volunteerPhone?.nilIfBlank) != nil {
            return .callVolunteer(title: "打电话给陪跑员")
        }
        // `REMATCHING` 保留延长入口，`PENDING_MATCH` 不保留（见 `PrimaryAction.keepWaiting`）。
        // 判据走 `offersBlindRunnerKeepWaitingControl` 而不是就地写 `== .rematching`：
        // 「哪些态有这个按钮」有三处要问（这里、`repeatStatus` 的附带播报、
        // `ORDER_CANCELLATION_WARNING` 的正文覆盖），各写一份必然漂开。
        if order.status.offersBlindRunnerKeepWaitingControl, canKeepWaiting {
            return .keepWaiting(title: KeepWaitingCopy.buttonTitle)
        }
        // 设计稿的匹配态主按钮位是空的 —— 那一态用户没有该做的事，摆一个按钮
        // 反而会让盲人以为等待期有一件必须完成的操作。
        return nil
    }
}
