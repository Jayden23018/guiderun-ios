import Foundation

// MARK: - Escort Needs（志愿者侧「本单为视障跑者」提示位）

/// 志愿者见面前必须知道的一条陪跑要求。
///
/// 存在理由：`visionLevel` / `tetherPreference` 在契约里躺了很久，志愿者端**一处都没展示**
/// （`hasGuideDogThisRun` 也只有订单信息卡里的一行）。数据早就送到了，是前端没给它版位。
/// 对志愿者来说这三项决定的是见面第一个动作 —— 尤其 `tetherPreference`：
/// 该递陪跑绳、该让对方挽住手臂、还是只用口令，抓错方式对盲人是实打实的身体风险。
struct EscortNeed: Equatable, Identifiable {
    enum Kind: String, Hashable {
        case guideDog
        case vision
        case tether
        /// 档案里三项都没填。**不是「无要求」** —— 是「不知道」，得当面问。
        case unstated
    }

    let kind: Kind
    let symbolName: String
    let title: String
    let value: String

    var id: Kind { kind }

    /// 认得出字段、但认不出取值时的落点。
    ///
    /// 不念 rawValue（那是内部标识符），也**不静默丢掉这一行**：丢掉等于告诉志愿者
    /// 「跑者没有偏好」，而真实情况是「跑者填了，只是这个版本的 App 不认识」。
    /// 引导方式认错的后果是见面第一下就抓错人。
    static let confirmInPerson = "请当面与跑者确认"

    /// 导盲犬那一行的唯一构造点。
    ///
    /// 抽出来是因为它有**两个**数据源：接单后的 `OrderDetailResponse.hasGuideDogThisRun`，
    /// 以及接单前的派单载荷 `WSNewOrder.hasGuideDog`（通话磨合期志愿者拿不到订单详情，
    /// 后端 `OrderQueryService.getOrder` 只认 `order.volunteer`，那一态它恒为 null → 403）。
    /// 两处各抄一份文案，改一处必漏一处。
    /// 档案里视力与引导方式都没给。**不是「无要求」** —— 是「不知道」，得当面问。
    /// 档案不全时志愿者更需要被提醒去问，而不是看到一片空白然后自己猜一种带法。
    static let runnerDidNotSay = EscortNeed(
        kind: .unstated,
        symbolName: "questionmark.circle",
        title: "引导方式",
        value: "跑者没有填写，出发前请当面问清楚怎么带"
    )

    /// 视力与引导方式**都**没给（各自按 `isUnprovided` 判）。订单页与邀请卡共用这一个判据（#472）。
    static func runnerGaveNoGuidance(visionLevel: String?, tetherPreference: String?) -> Bool {
        VisionLevel.isUnprovided(visionLevel) && TetherPreference.isUnprovided(tetherPreference)
    }

    static let guideDogThisRun = EscortNeed(
        kind: .guideDog,
        symbolName: "pawprint.fill",
        title: "导盲犬",
        value: "本次携带，请预留通行空间"
    )
}

extension Array where Element == EscortNeed {
    /// 提示位合成的一句话。读屏把整块当**一个**焦点读，避免逐行滑过时漏掉其中一条。
    var escortNeedsAnnouncement: String {
        (["本单为视障跑者"] + map { "\($0.title)：\($0.value)" }).joined(separator: "。")
    }
}

extension OrderDetailResponse {
    /// 提示位的内容。**空数组 = 整块不渲染。**
    ///
    /// 可见性逐字段判，不是一刀切：
    /// - `hasGuideDogThisRun` **不走** `disclosesBlindRunnerNotesToVolunteer` 闸 —— 它在
    ///   `AvailableOrderResponse` 与 `WSNewOrder` 里本来就下发给还没接单的志愿者
    ///   （取值空间封闭，且是「我接不接得下来」的判据，见那两处的契约说明）。
    /// - `visionLevel` / `tetherPreference` **走闸**：`AGENTS.md §8` 要求接单前隐藏敏感健康信息，
    ///   而视力程度就是其中最直接的一项。闸的判据（含 `.rematching` 与 `.unknown` 默认关）
    ///   复用 `disclosesBlindRunnerNotesToVolunteer`，不在这里就地写 `!= .pendingMatch`。
    ///
    /// ⚠️ 眼下**接单前拿不到**这两个字段：派单弹窗吃的是 `WSNewOrder`，它只有
    /// `pacePreference` / `hasGuideDog`。所以这道闸此刻拦不到任何东西，它防的是
    /// 「以后有人把一份接单前的 `OrderDetailResponse` 喂进这个视图」。
    /// 让后端在派单载荷里补这两项的请求已进 handoff。
    ///
    /// 通话磨合（`.pendingIntroCall`）同理，且更彻底：那一态志愿者连 `OrderDetailResponse`
    /// 都取不到（`OrderQueryService.getOrder` 只认 `order.volunteer`，通话期它是 null → 403），
    /// 所以志愿者侧通话页走的是 `WSNewOrder.escortNeeds` —— 只剩导盲犬那一行。
    ///
    /// ⚠️ 闸关着时**「跑者没有填写」那条兜底也不会出现**（它在 `guard` 之后）。
    /// 这是有意保留的既有行为：接单前把「后端没给我」说成「跑者没填」是另一种误导，
    /// 而 `EscortNeedsTests.testHidesHealthFieldsAfterTheVolunteerDroppedOut` 逐字钉着空数组。
    var escortNeeds: [EscortNeed] {
        var needs: [EscortNeed] = []

        if hasGuideDogThisRun == true {
            needs.append(.guideDogThisRun)
        }

        guard status.disclosesBlindRunnerNotesToVolunteer else { return needs }

        // 两项都没给（缺失或 `NOT_SPECIFIED`）⇒ 只给一句兜底，不出两行「请当面与跑者确认」（#472）。
        // 后端 #800 起新建档两项默认都是 `NOT_SPECIFIED`，这是新跑者的常态，不是边缘情况。
        guard !EscortNeed.runnerGaveNoGuidance(visionLevel: visionLevel, tetherPreference: tetherPreference) else {
            needs.append(.runnerDidNotSay)
            return needs
        }

        if let raw = visionLevel?.nilIfBlank {
            needs.append(EscortNeed(
                kind: .vision,
                symbolName: "eye.slash",
                title: "视力情况",
                value: VisionLevel(rawValue: raw)?.escortDisplayName ?? EscortNeed.confirmInPerson
            ))
        }

        if let raw = tetherPreference?.nilIfBlank {
            needs.append(EscortNeed(
                kind: .tether,
                symbolName: "link",
                title: "引导方式",
                value: TetherPreference(rawValue: raw)?.displayName ?? EscortNeed.confirmInPerson
            ))
        }

        return needs
    }

    /// 提示位合成的一句话。读屏把整块当**一个**焦点读，避免逐行滑过时漏掉其中一条。
    var escortNeedsAnnouncement: String {
        escortNeeds.escortNeedsAnnouncement
    }
}

extension WSNewOrder {
    /// 接单**前**能给志愿者看的陪跑要求 —— 只有导盲犬那一行。
    ///
    /// 派单载荷刻意只带取值空间封闭的字段（`pacePreference` / `hasGuideDog`），
    /// 自由文本与 `visionLevel` / `tetherPreference` 都不在其中（见 `WSNewOrder` 的类型注释
    /// 与 `AGENTS.md §8`）。所以这里**没有闸可判**：能给的就这一条，判据在数据源上，
    /// 不在状态上。
    ///
    /// 用在通话磨合页（`VolunteerIntroCallView`）：那一刻志愿者取不到 `OrderDetailResponse`
    /// （后端 `OrderQueryService.getOrder` 只认 `order.volunteer`，通话期恒为 null → 403）。
    var escortNeeds: [EscortNeed] {
        hasGuideDog == true ? [.guideDogThisRun] : []
    }
}
