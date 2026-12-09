import CoreLocation
import SwiftUI

extension BlindOrderStatusView {
    @ViewBuilder
    var content: some View {
        if let transition = viewModel.matchFound, !transition.revealed {
            // 找到陪跑员那一刻的前 0.3 秒（#926）：订单已经换了，屏上先留旧 ① 打勾。
            // 揭开时两支在 `withAnimation` 里互换，`.transition(.opacity)` 就是稿里的标题交叉淡入。
            matchFoundContent(transition)
                .transition(.opacity)
        } else if let order = viewModel.order, BlindOrderStage.resolve(order.status) != nil {
            // 订单页 v7 ①–④（#917）：匹配中、商量见面安排、已约好。出发起走下一支（#918）。
            stageContent(order)
                .environment(\.blindOrderStageArrival, viewModel.matchFound?.revealed == true && !reduceMotion)
                .transition(.opacity)
        } else if let presentation = flowPresentation, let order = viewModel.order, order.status.usesBlindTrackingMap {
            // 出发起四态（⑤–⑧）。改版前这里还有第三支：改版前的四步骨架 `BlindOrderFlowView`。
            // 上一支（①–④）与这一支已经接走 `blindOrderFlowStep` 的全部九态，那一支走不到，2026-11-30 删除（#948）。
            // 判据写进条件里而不是留一个空的 else：哪天有一态有骨架却两支都不认，它往下落到只读退路，
            // 不会落成一屏空白（`AGENTS.md` 硬约束：盲人端「点了没反应」就是事故）。
            //
            // 🔴 `debugMockControls` 在各页的 ScrollView 里（走 footer），不挂在外层：挂外层时横屏
            // 可用高度约 390pt，mock 按钮会把正文压没（2026-09-16 横屏审计 `Contrast failed` 的真因）。
            // 订单页 v7 / 2026-12-10：出发、已到达、陪跑中、已完成四态同一个分支，地图常驻，状态切换时不重建，只换抽屉。
            mapTrackingContent(presentation, order: order)
        } else if let order = viewModel.order, order.status.usesBlindTerminalPage {
            // 已取消 / 暂无陪跑员（#946）：v7 外壳，竖线停在中断那一步，见 `BlindOrderStatusView+Terminal.swift`。
            terminalContent(order)
        } else if usesLoadingShell {
            // 订单还没拿到（#946）：v7 外壳 + 转圈。此前走下面那条只读退路，每次进页面都闪一下改版前那页。
            loadingShellContent
        } else {
            // 只读退路：只剩 `.unknown`。
            // 这一条**不许删** —— 后端加状态时它是未知态唯一的落点。
            trackingContent
        }
    }

    /// 骨架与 v7 地图页共用的 footer：结果面、「不再匹配」的结果一行、Mock 调试区。
    @ViewBuilder
    func flowSkeletonFooter(_ order: OrderDetailResponse) -> some View {
        VStack(spacing: 16) {
            flowFooter(order)
            // 已完成那一幕的评价与「设为固定搭档」2026-11-12 起当页放（#968，卡片在 `runCardsContent`），
            // 取代 11-07「只留绿色卡」（#831）。举报与不再匹配仍收进这个人的页面（`BlindPartnerDetailView`）。
            // 其余状态的举报 / 不再匹配 2026-11-11 起在顶栏「···」，这里只留结果一行。
            CounterpartBlockOutcome(viewModel: counterpartSafety)
            debugMockControls(order)
        }
    }

    /// 这一刻是不是 v7 ⑤–⑧ 地图页。导航栏、工具栏的分流都读它（同 `usesStagePage`）。
    var usesTrackingMapPage: Bool {
        flowPresentation != nil && viewModel.order?.status.usesBlindTrackingMap == true
    }

    /// 订单页 v7 ⑤–⑧（#918；⑦ ⑧ 2026-12-10 接回，`docs/ui/mockups/run-map-drawer-20261210/`）。
    /// 竖线与顶栏用 #917 的组件；求助只在右上角胶囊。⑦ ⑧ 抽屉里不放竖线（v8 DECISION），顶栏、底栏、结果面与 ⑤ ⑥ 共用。
    private func mapTrackingContent(_ presentation: BlindOrderFlowPresentation, order: OrderDetailResponse) -> some View {
        let usesRunDrawer = presentation.phase.usesRunCardsPage
        let isFinished = presentation.phase == .finished
        return BlindOrderTrackingView(
            status: order.status,
            mapInput: BlindTrackingMapInput(
                meetPoint: order.startCoordinate,
                volunteer: viewModel.latestVolunteerCoordinate,
                // 只用真实定位（`effectiveBackendLocation` 里做唯一一次 GCJ-02 转换），不拿 Demo 默认点取景。
                me: locationService.currentLocation == nil ? nil : locationService.effectiveBackendLocation,
                route: order.status == .inProgress ? viewModel.liveRunRoute : finishedRoute(order)
            ),
            topBar: mapTrackingTopBar,
            bottom: mapTrackingBottom(presentation, order: order),
            handleLabel: usesRunDrawer
                ? (isFinished ? BlindTrackingDrawerCopy.finishedHandleLabel : BlindTrackingDrawerCopy.runningHandleLabel)
                : BlindTrackingDrawerCopy.handleLabel,
            handleHint: usesRunDrawer
                ? (isFinished ? BlindTrackingDrawerCopy.finishedHandleHint : BlindTrackingDrawerCopy.runningHandleHint)
                : BlindTrackingDrawerCopy.handleHint,
            drawer: { detent in
                if usesRunDrawer {
                    runDrawerContent(presentation, order: order, detent: detent)
                } else {
                    BlindOrderTrackingDrawer(
                        presentation: presentation,
                        order: order,
                        distanceText: viewModel.volunteerDistanceToStartText,
                        onCallVolunteer: { dialVolunteer(order) },
                        onEditRunnerMessage: order.status.acceptsRunnerMessage ? { showRunnerMessage = true } : nil,
                        onArrivalCancel: { showCancelConfirmation = true }
                    )
                }
            },
            timeline: {
                if !usesRunDrawer, let input = BlindOrderTrackingLayout.timelineInput(
                    status: order.status,
                    place: order.meetSpotNote?.nilIfBlank ?? order.startAddress?.nilIfBlank
                ) {
                    BlindOrderTimelineView(input: input) { _ in EmptyView() }
                } else if usesRunDrawer, !isFinished {
                    // ⑦ 不放竖线。这一格只在抽屉拉起后看得见、点得到（外壳按进度给透明度），正好放「点空白 = 按主按钮」：
                    // 「播报当前数据」按错了没有后果；「完成」会离开页面，所以 ⑧ 不给。
                    BlindRunTapBlankArea { handleFlowPrimaryAction(presentation, order: order) }
                }
            },
            footer: { flowSkeletonFooter(order) }
        )
    }

    /// 跑完了地图上的整条路线：跑后拉的轨迹；还没拉到时先用跑步中最后一次拿到的那份，地图不至于先退回集合点再跳。
    private func finishedRoute(_ order: OrderDetailResponse) -> [CLLocationCoordinate2D] {
        guard order.status == .completed else { return [] }
        if let route = trackViewModel.track?.primaryRouteCoordinates, route.count >= 2 { return route }
        return viewModel.liveRunRoute
    }

    /// ⑦ 陪跑中 / ⑧ 已完成的抽屉内容（定稿 `run-map-drawer-20261210/`，数字块与行沿用 `run-screen-fullbleed-20261201/`）。
    private func runDrawerContent(
        _ presentation: BlindOrderFlowPresentation,
        order: OrderDetailResponse,
        detent: BlindTrackingDrawerDetent
    ) -> some View {
        let isFinished = presentation.phase == .finished
        return BlindRunDrawerContent(
            isFinished: isFinished,
            detent: detent,
            partnerName: order.volunteerName,
            partnerSpokenName: order.volunteerNameForSpeech,
            stats: viewModel.trackStats,
            isLocationFresh: viewModel.isDeviceLocationFresh,
            isLiveSharing: shareViewModel.isLiveSharing,
            plannedDistanceMeters: order.plannedDistanceMeters,
            finishSafetyCard: order.isAwaitingBlindSafetyConfirmation
                ? BlindFinishSafetyCard(isConfirming: viewModel.isPerformingAction) { Task { await viewModel.confirmSafe() } }
                : nil,
            finishedTimeRange: finishTimes.range
        ) {
            // 跑步中不放「让陪跑员的手机响」（负责人 2026-12-01 装机后：「太大太丑，而且也不能让他手机响，删掉这个按钮」）。
            // 汇合阶段（⑥ 抽屉）那一枚不受影响。
            if isFinished {
                BlindRunFinishedCards(order: order, isExpanded: detent == .expanded, feedback: runFeedback)
            }
        }
    }

    /// ⑤–⑧ 顶栏：压在地图上。求助走云端还是本地拨号由 `sosMode` 判（只有 `IN_PROGRESS` 是云端）。
    private var mapTrackingTopBar: BlindOrderTopBar {
        BlindOrderTopBar(
            surface: .onMap,
            onBack: { dismiss() },
            onRepeatStatus: { viewModel.repeatStatus() },
            // ⑤–⑧ 原本没有次要操作；举报 / 不再匹配收进「···」后才有（跑步中由判定给空，不出「···」）。
            menu: counterpartMenuItems,
            sosMode: sosMode,
            onHelp: { showSafetyHub = true },
            // 跑步中那一幕没有「···」（防误触），其余各态都给「这一单的消息」（#1025）。
            messagesOrderId: flowPresentation?.phase.isRunning == true ? nil : orderId
        )
    }

    /// ⑤–⑧ 底栏：只剩主按钮，深色胶囊（同 ①–④）。求助已挪到右上角胶囊（DECISION 第 1 条），这里不再放第二个版位。
    private func mapTrackingBottom(
        _ presentation: BlindOrderFlowPresentation,
        order: OrderDetailResponse
    ) -> OrderFlowBottomActions {
        OrderFlowBottomActions(
            owner: .blindRunner,
            primary: presentation.primaryAction.map { action in
                OrderFlowPrimaryAction(
                    title: action.title,
                    systemImage: action.systemImage,
                    isEnabled: action.isEnabled,
                    accessibilityHint: action.blindAccessibilityHint,
                    action: { handleFlowPrimaryAction(presentation, order: order) }
                )
            },
            safetyHub: nil,
            usesNavyPrimary: true
        )
    }

    /// 骨架信息列表之后那块「刚才那一下的结果」。**三态正常时整块为空。**
    ///
    /// 这不是补充装饰，是把改版前那条滚动列表末尾的**可见失败面**接回来：骨架换掉
    /// `trackingContent` 的同时也换掉了 `viewModel.errorMessage` 与实时分享结果提示
    /// 唯一的渲染点。少了它，失败只剩一句 TTS，而不开读屏的低视力用户屏幕上零变化。
    ///
    /// 短信降级按钮同样在这里：`showSMSFallback` 只在实时分享失败后为真，
    /// 而那一刻「把行程告诉家人」这件事仍然做得到 —— 收走入口等于把人支上死路。
    @ViewBuilder
    func flowFooter(_ order: OrderDetailResponse) -> some View {
        VStack(spacing: 10) {
            // 跑步中不再有节奏按钮（2026-10-07 方向 A，负责人：「跑者和陪跑员会直接沟通」）。
            // 跑步中这一屏只剩「听当前状态」与底部求助，跑者基本不需要碰手机。
            // 求助的结果面。**不额外判相位** —— 云端求助只在 `IN_PROGRESS` 可发
            // （`canBlindRunnerTriggerEmergency`），所以这三块在别的幕里本来就恒为空；
            // 多一道相位闸只会多一个能判错的地方，而判错的方向是「求助失败了却没有兜底按钮」。
            BlindRunSafetyResultSection(
                coordinator: appState.emergencyCoordinator,
                onLocalCall: { showEmergencyCallOptions = true },
                onCancelOwnEmergency: { showEmergencyCancelConfirmation = true }
            )

            if let notice = shareViewModel.notice {
                Text(notice.text)
                    .font(AppFonts.body())
                    .foregroundColor(notice.isProblem ? AppColors.destructive : AppColors.Flow.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(notice.text)
                    .accessibilityIdentifier("blindOrderStatusShareRunPlanNotice")
            }

            // 只在实时分享走不通时露出来。`canSendText` 一并判掉：这台设备本来就发不了
            // 短信时摆出降级入口，等于把用户支上一条同样走不通的路。
            if shareViewModel.showSMSFallback, MessageComposeSheet.canSendText {
                runPlanShareButton(
                    title: RunPlanLiveShareCopy.smsFallbackButtonTitle,
                    hint: RunPlanLiveShareCopy.smsFallbackHint,
                    identifier: "blindOrderStatusShareRunPlanButton",
                    tint: AppColors.primary,
                    action: { shareRunPlanBySMS(order) }
                )
            }

            // 字号用 `AppFonts.body()`，**不用骨架的 13pt `rowDetail`** ——
            // 这是这一页唯一的可见失败面，而它替代的那处（`trackingContent` 末尾）
            // 就是 body。为了跟骨架的视觉调性一致而把它调小一档，等于专门在
            // 「不开读屏的低视力用户唯一能读到失败原因的地方」减字号。
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.destructive)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(errorMessage)
                    .accessibilityIdentifier("blindOrderFlowErrorMessage")
            }
        }
    }

    /// 本地拨号弹窗的第一句该说哪一种。判据与 `BlindRunnerTabView.callContext` 逐字相同：
    /// 云端那条路此刻通不通，就决定了「刚才那一下到底发生了什么」是哪个答案。
    var emergencyCallContext: EmergencyCallContext {
        EmergencyCallContext.runner(for: sosMode)
    }

    /// 求助中心底部那条走云端还是本地拨号。跑步中登录已过期（#376）落本地拨号那一档。
    var sosMode: BlindHomeSOSMode {
        BlindHomeSOSMode.resolve(
            order: viewModel.order,
            role: appState.activeRole,
            isSessionExpired: appState.isSessionExpiryDeferred
        )
    }

    /// 求助中心那一格按下去：起分享还是停分享。
    ///
    /// **分流放在这里而不是弹层里**：起分享要先过明示同意那道门
    /// （`RunPlanShareConsentStep.next`，判定见 `requestLiveShare`），
    /// 而「同意过没有」是按用户存的本地状态，弹层拿不到也不该拿到。
    func toggleLiveShare() {
        if shareViewModel.isLiveSharing {
            Task { await shareViewModel.stopLiveShare() }
        } else {
            requestLiveShare()
        }
    }

    /// 约好态的主按钮与汇合页的「打电话给<陪跑员>」共用。
    ///
    /// 拨号一律经 `EmergencyDialer`：它拦掩码串、并只取数字位；掩码串若不拦会拼成 `tel://1381234`，
    /// 而空号在界面上看不出任何异常（守卫 `raw-open-url` 拦绕开它的写法）。
    /// 拿不到号码时**出声**：按钮只在拼得出 URL 时才渲染，走到这里说明轮询间号码被收回了 ——
    /// 静默 return 在盲人端就是「点了没反应」。
    func dialVolunteer(_ order: OrderDetailResponse) {
        guard let url = EmergencyDialer.telURL(for: order.volunteerPhone?.nilIfBlank) else {
            speechService.speakError("暂时无法获取陪跑员电话，请稍后重试。")
            return
        }
        EmergencyDialer.dial(url)
    }

    private func handleFlowPrimaryAction(
        _ presentation: BlindOrderFlowPresentation,
        order: OrderDetailResponse
    ) {
        switch presentation.primaryAction {
        case .callVolunteer:
            dialVolunteer(order)
        case .openIntroCall:
            // 通话态 2026-11-11 起走 v7 同页（`stageContent`），骨架不再渲染这一态，走不到这里。
            break
        case .keepWaiting:
            Task { await viewModel.keepWaiting() }
        case .startRun:
            Task { await viewModel.startRun() }
        case .startRunLocked:
            // 不可按（`.disabled()`），走不到这里。显式分支理由同 `.preparing`。
            break
        case .announceStats:
            // 与导航栏那枚「重复当前状态」是**同一个函数**：`repeatStatus` 播的就是
            // 状态 + 里程 / 时长 / 配速（用播报口径，不是屏幕上那个 `9'06"`）。
            // 两处各写一份的下场是跑步中那屏播的和别处不一样，而没有人会发现。
            viewModel.repeatStatus()
        case .done:
            // 「完成」只是离开这一页（订单早已是 `COMPLETED`，结束权在陪跑员手上）。
            dismiss()
        case .preparing:
            // 倒计时那三秒按钮是 `.disabled()` 的，走不到这里。留一个显式分支而不是
            // 并进 `nil`：`PrimaryAction` 加档时编译器会逼一次决策。
            break
        case nil:
            break
        }
    }

    private var trackingContent: some View {
        ScrollView {
            VStack(spacing: 24) {
                // 加载态 2026-11-11 起走 `loadingShellContent`（#946），这里只会有订单。
                if let order = viewModel.order {
                    // 顺序即优先级：状态（一句话 + 一个数字）→ 这一态唯一的主动作 →
                    // 同一态的次级动作 → 附属动作 → 其余全部下沉。此前主动作排在第 4 位，
                    // 读屏要滑过状态卡、地图、生命周期卡才够得着。
                    //
                    // `actionSection` 2026-08-19 从第 8 位提到这里：它装的是这一态的状态机动作，
                    // 与上面的主动作同族；「把行程告诉家人」是附属动作。
                    // 这条退路现在只接 `.unknown`，原来的「等待中取消」已走不到，2026-12-04 删除。
                    statusHeader(order)
                        .accessibilityFocused($statusHeaderFocused)
                    volunteerCallSection(order)
                    keepWaitingSection(order)
                    actionSection(order)
                    runPlanShareSection(order)
                    dispatchAlgorithmNoticeSection(order)
                    peerMapSection(order)
                    CounterpartBlockOutcome(viewModel: counterpartSafety)
                    orderInfoSection(order)
                    statusLogSection
                    debugMockControls(order)
                }

                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.destructive)
                        .accessibilityLabel(errorMessage)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            // 这一页在 iPad 上最吃亏：状态卡、生命周期、订单信息全是长文本行，
            // 不限宽时一行横跨 1024pt。见 `BlindLayout.readableContentWidth`。
            .readableContentColumn()
        }
    }
}
