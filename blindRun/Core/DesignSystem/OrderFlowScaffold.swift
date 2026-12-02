import SwiftUI

// 订单页外壳 `OrderFlowScaffold`（可滚动卡片列 + 贴底操作区）原在这里，最后一个调用点是改版前的
// 盲人四步骨架，2026-11-30 随骨架删除（#948）。现在各订单页自带外壳，只共用下面这条底栏。

// MARK: - 底部操作区

/// 主按钮（可能为空）+ 可选的「求助与安全」。
///
/// 设计意图：旧版把打电话、修改取消、求助三个按钮并排，重点不清。这里最多两个版位，
/// 且第二个的文案与位置**永不变化** —— 视障用户靠位置记忆操作。
///
/// 两个能力是为设计交付文档 v3 加的，**跑者端同样用得上**：
///
/// - `caption`：按钮**上方**那行小字（汇合态「见面并握好引导绳后再按」）；
/// - `safetyHub == nil`：整枚「求助与安全」不出现（陪跑员端的邀请态、跑者已取消态）。
struct OrderFlowBottomActions: View {
    /// 哪一端在用这条底栏。**只决定两枚按钮的 `accessibilityIdentifier`。**
    ///
    /// 🔴 **为什么不是一个 `identifier: String` 参数**（那样写更短，而且是我的第一版）：
    /// `scripts/hooks/guard.mjs` 的 `stale-ui-test-identifier` 只认**字面量调用形式**
    /// `accessibilityIdentifier("x")`（正则 `accessibilityIdentifier\(\s*"`）。
    /// 把 id 变成参数之后，App 侧那份 identifier 清单里就再也没有这两个 id ——
    /// 守卫会把 UI 测试里对它们的引用全判成「App 侧不存在」，而**运行时其实是好的**。
    /// 也就是说：改成参数不会弄坏 App，会弄瞎那道唯一能发现 UI 测试漂移的检查
    /// （本仓库 CI 跑不了 XCTest，红用例照样能合进 main）。
    ///
    /// 所以这里按 owner 分支、两边各写一个字面量。多三行，换守卫继续看得见。
    enum Owner {
        case blindRunner
        /// 盲人端「先通个电话」页。它是盖在订单页上的全屏页，与订单页用同一个 id
        /// 会让找订单页主按钮的 UI 用例摸到通话页的「打电话」上。
        case blindIntroCall
        case volunteer
    }

    let owner: Owner
    let primary: OrderFlowPrimaryAction?
    /// 主按钮与「求助与安全」之间的「打电话给<对方>」。`nil` = 不出现（只有盲人端汇合页给）。
    var call: OrderFlowCallAction? = nil
    /// 主按钮下面的次要按钮（「先通个电话」页的「再打一次」「换一位」「不合适」）。`nil` = 没有。
    ///
    /// 是一块视图而不是一组参数：每枚按钮的 `accessibilityIdentifier` 必须以字面量写在调用方
    /// （理由同 `Owner`），参数化就会弄瞎 `stale-ui-test-identifier` 守卫。
    var secondary: AnyView? = nil
    /// `nil` = 这一屏不提供求助与安全。
    let safetyHub: OrderFlowSafetyHubAction?
    /// 主按钮用订单页 v7 的深色胶囊（`BlindOrderStageButton`），不用黄色。
    /// 负责人 2026-11-12：开跑后的按钮「应该统一变成我的那一个深黑色」；同日批准订单流程两端主按钮统一藏青（#971），
    /// 所以默认打开，陪跑员端地图三态（`VolunteerOrderFlowPage+Drawer`）也走它。传 `false` 走 `FlowActionButton(.primary)`（同为藏青，形状是圆角矩形）。
    var usesNavyPrimary = true
    /// 跑步中 / 跑完了页（整屏版，2026-12-01）：底栏不画自己的底色和上沿分隔线，页底一直铺到屏幕底。
    /// 那一页的内容在底栏上方滚动、不从栏下面透上来（`RunCardsScaffold` 是上下排，不是叠放），所以不需要实色底挡字。
    var isPlain = false

    var body: some View {
        VStack(spacing: FlowMetrics.actionButtonSpacing) {
            // 跑步中登录过期（#376）。放在底栏里、按钮上方，把按钮往上推而不是盖住它们；没有暂缓时不渲染。
            SessionExpiryNotice()

            if let primary {
                if let caption = primary.caption {
                    // 🔴 **对读屏隐藏，同一句话改走主按钮的 hint**（见 `OrderFlowPrimaryAction.caption`）。
                    // 既渲染成独立元素又挂进 hint，VoiceOver 会把它念两遍；
                    // 而只挂 hint 不渲染，不开读屏的低视力用户就完全看不到这句话。
                    Text(caption)
                        .flowFont(FlowFonts.rowDetail())
                        .foregroundColor(AppColors.Flow.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }

                if usesNavyPrimary {
                    tagPrimary(
                        BlindOrderStageButton(
                            title: primary.title,
                            systemImage: primary.systemImage,
                            style: .solid,
                            isEnabled: primary.isEnabled && !primary.isLoading,
                            isLoading: primary.isLoading,
                            accessibilityHint: primary.resolvedAccessibilityHint,
                            action: primary.action
                        )
                    )
                } else {
                    tagPrimary(
                        FlowActionButton(
                            primary.title,
                            systemImage: primary.systemImage,
                            style: .primary,
                            isLoading: primary.isLoading,
                            isEnabled: primary.isEnabled,
                            accessibilityHint: primary.resolvedAccessibilityHint,
                            action: primary.action
                        )
                    )
                }
            }

            if let secondary {
                secondary
            }

            if let call {
                tagCall(
                    FlowActionButton(
                        call.title,
                        systemImage: "phone.fill",
                        style: .call,
                        accessibilityHint: call.accessibilityHint,
                        action: call.action
                    )
                )
            }

            if let safetyHub {
                tagSafetyHub(
                    FlowActionButton(
                        EmergencySafetyCopy.hubTitle,
                        systemImage: "shield",
                        style: .help,
                        accessibilityLabel: EmergencySafetyCopy.hubAccessibilityLabel,
                        accessibilityHint: EmergencySafetyCopy.hubAccessibilityHint,
                        action: safetyHub.action
                    )
                )
            }
        }
        .padding(.horizontal, FlowMetrics.pageHorizontalPadding)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .readableContentColumn()
        // 恒实色，不用材质。理由与订单页那条旧底栏同源（`docs/05-page-specs.md`）：
        // 这一条压着滚动内容，材质会让正文从按钮底下透上来，成了文字叠文字 ——
        // 而那正好打掉低视力用户唯一的通道，且对比度审计查不出来
        // （它查静态配色，不查两层内容叠在一起）。
        .background(isPlain ? Color.clear : AppColors.Flow.surface)
        .overlay(alignment: .top) {
            // 底栏与内容之间唯一的边界。**不调透明度** —— 25% 下只有约 1.4:1，
            // 够不到 WCAG 1.4.11 对控件边界要求的 3:1。
            if !isPlain {
                Rectangle()
                    .fill(AppColors.Flow.separator)
                    .frame(height: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // 底栏自己的 identifier：无障碍审计据它的上沿放过「滚到栏后面、看不见」的元素
        // （同陪跑员跑步页 `volunteerRunningBottomBar`）。2026-10-06 横屏下 v2 头卡把副文与信息卡
        // 推到了栏后面，审计取到的全是栏的底色、判「对比度不足」。
        // `.contain` 必须在前：容器的 identifier 否则会盖掉两枚按钮各自的 id（记忆 `accessibility-identifier-overwrites-children`）。
        .accessibilityElement(children: .contain)
        .modifier(BottomBarIdentifier(owner: owner))
    }

    /// 见 `Owner` 上那段：identifier 必须以字面量调用的形式出现在 App 代码里。
    @ViewBuilder
    private func tagPrimary<V: View>(_ view: V) -> some View {
        switch owner {
        case .blindRunner: view.accessibilityIdentifier("blindOrderFlowPrimaryButton")
        case .blindIntroCall: view.accessibilityIdentifier("blindIntroCallPrimaryButton")
        case .volunteer: view.accessibilityIdentifier("volunteerOrderFlowPrimaryButton")
        }
    }

    @ViewBuilder
    private func tagCall<V: View>(_ view: V) -> some View {
        switch owner {
        case .blindRunner: view.accessibilityIdentifier("blindOrderFlowCallButton")
        case .blindIntroCall: view.accessibilityIdentifier("blindIntroCallCallButton")
        case .volunteer: view.accessibilityIdentifier("volunteerOrderFlowCallButton")
        }
    }

    @ViewBuilder
    private func tagSafetyHub<V: View>(_ view: V) -> some View {
        switch owner {
        case .blindRunner: view.accessibilityIdentifier("blindOrderFlowSafetyHubButton")
        case .blindIntroCall: view.accessibilityIdentifier("blindIntroCallSafetyHubButton")
        case .volunteer: view.accessibilityIdentifier("volunteerOrderFlowSafetyHubButton")
        }
    }
}

/// 底栏容器的 identifier。字面量分支的理由同 `OrderFlowBottomActions.Owner`。
private struct BottomBarIdentifier: ViewModifier {
    let owner: OrderFlowBottomActions.Owner

    func body(content: Content) -> some View {
        switch owner {
        case .blindRunner: content.accessibilityIdentifier("blindOrderFlowBottomBar")
        case .blindIntroCall: content.accessibilityIdentifier("blindIntroCallBottomBar")
        case .volunteer: content.accessibilityIdentifier("volunteerOrderFlowBottomBar")
        }
    }
}

/// 底部那枚黄按钮的全部参数。
struct OrderFlowPrimaryAction {
    let title: String
    var systemImage: String?
    var isLoading = false
    /// `false` ⇒ 走 `.disabled()`，读屏念「变暗」。见 `FlowActionButton.isEnabled` 上那段。
    var isEnabled = true
    /// 按钮**上方**那行小字。
    ///
    /// 它同时进 `accessibilityHint` —— 这句话讲的是「按下去之前要先做什么」，
    /// 属于按钮而不是屏幕，做成独立的读屏元素会让它出现在遍历顺序里的一个前后都没关系的位置。
    var caption: String?
    /// 额外的提示。与 `caption` 同时存在时拼在它后面。
    var accessibilityHint: String?
    let action: () -> Void

    /// `nil` 时 `FlowActionButton` 不挂修饰符 —— 传空串会**覆盖**自动合成的提示
    /// （`accessibilityHintIfPresent` 上有同一条说明）。
    var resolvedAccessibilityHint: String? {
        let parts = [caption, accessibilityHint].compactMap { $0?.nilIfBlank }
        return parts.isEmpty ? nil : parts.joined(separator: "。")
    }
}

/// 「打电话给<对方>」那一枚。号码**不进**标题与提示（VoiceOver 外放，理由同 `primaryActionHint`）。
struct OrderFlowCallAction {
    let title: String
    var accessibilityHint: String?
    let action: () -> Void
}

/// 「求助与安全」那一枚。文案与图标固定，只有落点由调用方给。
struct OrderFlowSafetyHubAction {
    let action: () -> Void
}
