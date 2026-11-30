import SwiftUI

// MARK: - Emergency Contacts View

/// 紧急联系人管理页。始终由外层 `NavigationStack` 以 `NavigationLink` push 呈现
/// （资料页、设置页、引导流都在 `NavigationStack` 内）。
///
/// 版式照苹果「健康 › 医疗急救卡」的紧急联系人（#746）：概览一组、联系人一组、添加一组。
/// 添加的主路径是「从通讯录添加」—— 点了直接弹系统通讯录，选完进一页确认，按「添加」就存好（#807）
/// （苹果官方步骤：点「添加紧急联系人」→ 选一位联系人 → 选关系，support.apple.com/105072）。
struct EmergencyContactsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var speechService: SpeechService
    @StateObject private var viewModel = EmergencyContactsViewModel()
    @State private var editingTarget: EmergencyContactEditTarget?
    @State private var showContactPicker = false

    /// 🔴 **常驻 `ScrollView` + `VStack` + `GroupedCard`，不是 `List`**（#756）。`List` 是懒加载的：
    /// 分成「主联系人 / 其他联系人」两组后，真机整页审计 `.dynamicType` 放大字号重排，挤出屏幕的
    /// 「其他联系人」组标题和「手动输入」行不渲染，被判「改不了字号」，而最大字号那条用例里字明明放大了。
    /// 空闲时间页（#466）同一种换法真机转绿。别换回 `List`。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                GroupedCard {
                    Text(viewModel.listSummary)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, AppSpacing.medium)
                        .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(viewModel.listSummary)

                    // 成功提示跟着概览走：它俩说的是同一件事（当前状态），排在页首才有机会被看见。
                    if let statusMessage = viewModel.statusMessage {
                        Label(statusMessage, systemImage: "checkmark.circle.fill")
                            .font(AppFonts.body())
                            .foregroundColor(AppColors.success)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
                            .padding(.bottom, AppSpacing.medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel(statusMessage)
                    }

                    GroupedCardDivider()
                    Button {
                        viewModel.repeatStatus()
                    } label: {
                        cardRowLabel(EmergencyContactActionRowLabel(
                            title: "重复当前状态",
                            systemImage: "speaker.wave.2.fill",
                            tint: AppColors.primary,
                            isEnabled: true
                        ))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("重复当前状态")
                    .accessibilityHint("再次朗读紧急联系人数量和主联系人")
                }

                if let primary = viewModel.primaryContact {
                    // 主联系人单独一组 + 实心头像（负责人 2026-11-05 选的折中，#746）。组标题已经说了它是谁，行里不再写字。
                    // 没有唯一主联系人（加载中、空列表、后端数据异常）时走下面的单组写法，联系人一个不漏。
                    VStack(alignment: .leading, spacing: 8) {
                        GroupedCardHeader(text: "主联系人")
                        GroupedCard { contactRow(primary) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        GroupedCardHeader(text: "其他联系人")
                        GroupedCard {
                            ForEach(viewModel.contacts.filter { $0.id != primary.id }) { contact in
                                contactRow(contact)
                                GroupedCardDivider()
                            }
                            addRows
                        }
                        addLimitFooter
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        GroupedCardHeader(text: "紧急联系人（\(viewModel.contactCount) / \(EmergencyContactRules.maxCount)）\u{202F}") // 全角「）」后补窄空格防判截断
                        GroupedCard {
                            if viewModel.contacts.isEmpty {
                                RemoteContent(viewModel.listState, loadingLabel: "正在加载紧急联系人",
                                              failureIdentifier: "emergencyContactsRetryButton",
                                              retry: { Task { await viewModel.load() } }) { _ in
                                    Text("还没有紧急联系人，请至少添加一位。")
                                        .accessibilityLabel("还没有紧急联系人，请至少添加一位")
                                }
                                .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
                                .padding(.vertical, AppSpacing.medium)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                GroupedCardDivider()
                            } else {
                                ForEach(viewModel.contacts) { contact in
                                    contactRow(contact)
                                    GroupedCardDivider()
                                }
                            }
                            // 照医疗急救卡：添加行是联系人这一组的最后几行，不另起一组（也就少一个组标题要念）。
                            addRows
                        }
                        addLimitFooter
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableContentColumn()
        }
        .background(AppColors.Flow.page.ignoresSafeArea())
        .navigationTitle("紧急联系人")
        .refreshable {
            await viewModel.load()
        }
        .task {
            // configure 必须先于 load：load 依赖注入进来的 appState。
            viewModel.configure(with: appState, speechService: speechService)
            speechService.speak("紧急联系人管理。\(viewModel.listSummary)")
            await viewModel.load()
        }
        // 新增、编辑都推进一页，不再弹出层（#807）：返回就是取消，页内不必再找「取消」。
        // iOS 16 没有 `navigationDestination(item:)`，用 isPresented 包一层。
        .navigationDestination(isPresented: editingBinding) {
            editingDestination
        }
        .alert("紧急联系人提示", isPresented: failureAlertBinding) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    /// 两行都是整行按钮：「从通讯录添加」在前（能选就别打），「手动输入」在后。
    /// 满 5 位时两行一起禁用，原因写在组脚注里，同时进两行的读屏提示。
    @ViewBuilder
    private var addRows: some View {
        Button {
            showContactPicker = true
        } label: {
            cardRowLabel(EmergencyContactActionRowLabel(
                title: "从通讯录添加",
                systemImage: "plus.circle.fill",
                tint: AppColors.success,
                isEnabled: canStartAdding
            ))
        }
        .buttonStyle(.plain)
        .disabled(!canStartAdding)
        .accessibilityLabel("从通讯录添加紧急联系人")
        .accessibilityHint(
            viewModel.addBlockedReason
                ?? "打开系统通讯录选一位联系人，自动填入姓名和手机号。助盲跑只拿到你选的这一位"
        )
        .accessibilityIdentifier("emergencyContactAddFromContacts")
        .background(
            ContactPhonePicker(isPresented: $showContactPicker) { pick in
                // 能直接添加的进确认页（一次确认就存好，#807）；号码不是手机号、没有名字的进手动表单，值已填好。
                editingTarget = EmergencyContactAddConfirmPage.canConfirm(pick) ? .confirm(pick) : .picked(pick)
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        )

        GroupedCardDivider()
        Button {
            editingTarget = .new
        } label: {
            cardRowLabel(EmergencyContactActionRowLabel(
                title: "手动输入",
                systemImage: "keyboard",
                tint: AppColors.primary,
                isEnabled: canStartAdding
            ))
        }
        .buttonStyle(.plain)
        .disabled(!canStartAdding)
        .accessibilityLabel("手动输入新增紧急联系人")
        .accessibilityHint(viewModel.addBlockedReason ?? "填写姓名和手机号后添加")
        .accessibilityIdentifier("emergencyContactAddManually")
    }

    /// 卡片里一行的左右留白放进按钮标签里：放在按钮外面，两侧各 16pt 点不到
    /// （记忆 `button-frame-outside-label-does-not-grow-hit-area`）。
    private func cardRowLabel<Content: View>(_ content: Content) -> some View {
        content
            .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var addLimitFooter: some View {
        if let addBlockedReason = viewModel.addBlockedReason {
            Text(addBlockedReason)
                .font(AppFonts.body())
                .foregroundColor(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
                .accessibilityLabel(addBlockedReason)
        }
    }

    private var canStartAdding: Bool { viewModel.canAddContact && !viewModel.isMutating }

    /// 按返回退出新增 / 编辑页时，页内显示过的失败一并清掉，免得回到列表又弹一次。
    private var editingBinding: Binding<Bool> {
        Binding(
            get: { editingTarget != nil },
            set: { isPresented in
                guard !isPresented else { return }
                editingTarget = nil
                viewModel.isShowingFailure = false
            }
        )
    }

    @ViewBuilder
    private var editingDestination: some View {
        if case .confirm(let pick) = editingTarget {
            EmergencyContactAddConfirmPage(viewModel: viewModel, pick: pick) { added in
                if added { editingTarget = nil }
            }
        } else if let target = editingTarget {
            EmergencyContactFormView(
                viewModel: viewModel,
                contact: target.contact,
                initialPick: target.pick
            ) {
                editingTarget = nil
            }
        }
    }

    /// 新增 / 编辑页开着时不弹：被推进的页盖住的视图上呈现 alert 会被 SwiftUI 丢掉，
    /// 而那一页自己就把同一条 message 显示在页内，不会被挤出屏幕。
    ///
    /// 保存成功的回调不清 message：那条路径没有失败可清，白写一次 `@Published`。
    /// 用户按返回时由 `editingBinding` 清，失败已经显示在那一页里了。
    private var failureAlertBinding: Binding<Bool> {
        Binding(
            get: { editingTarget == nil && viewModel.isShowingFailure },
            set: { if !$0 { viewModel.isShowingFailure = false } }
        )
    }

    /// 行里只放内容，整行进编辑页；设为主联系人和删除都在编辑页里（#606）。
    /// Apple 通讯录式的「行 + 详情」：联系人多时列表仍然好扫读，空闲时间页也是这个写法（#481）。
    private func contactRow(_ contact: EmergencyContactResponse) -> some View {
        Button {
            editingTarget = .existing(contact)
        } label: {
            cardRowLabel(EmergencyContactRowLabel(contact: contact))
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isMutating)
        .accessibilityLabel(viewModel.accessibilityLabel(for: contact))
        .accessibilityHint(contact.isPrimary == true ? "修改资料或删除" : "修改资料、设为主联系人或删除")
    }
}

// MARK: - Edit Target

enum EmergencyContactEditTarget: Identifiable {
    case new
    /// 从列表页的「从通讯录添加」选中、但不能直接添加的人（号码不是手机号、没有名字）：手动表单打开时已填好。
    case picked(ContactPhonePick)
    /// 从通讯录选中、可以直接添加的人：进 `EmergencyContactAddConfirmPage`（#807）。
    case confirm(ContactPhonePick)
    case existing(EmergencyContactResponse)

    var id: Int64 {
        switch self {
        case .new: return -1
        case .picked: return -2
        case .confirm: return -3
        case .existing(let contact): return contact.id
        }
    }

    var contact: EmergencyContactResponse? {
        if case .existing(let contact) = self { return contact }
        return nil
    }

    var pick: ContactPhonePick? {
        if case .picked(let pick) = self { return pick }
        return nil
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        EmergencyContactsView()
            .environmentObject(AppState())
            .environmentObject(SpeechService())
    }
}
#endif
