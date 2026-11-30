import SwiftUI

// MARK: - Legal Documents Entry

/// 隐私政策 / 用户协议入口。放在「设置 → 关于」里，盲人端和志愿者端共用同一个 `AboutAidRunView`，
/// 所以这里写一份两边都覆盖。
///
/// **这是 App Store 审核 5.1.1 / 5.1.2 的阻塞项**：审核员必须能在应用内找到隐私政策，
/// 而他们是**未登录**状态 —— 所以入口不能藏在登录后的页面里，请求也不能带鉴权。
///
/// 落点由 `LegalDocumentKind.destination(in:)` 决定，两条分支都保证「可点且有内容」：
/// 后端下发了合法 http(s) 地址就开外链，否则（未配置 / 请求失败 / 地址非法）走内置文案页。
/// **绝不出现空白页、报错弹窗或禁用的灰按钮** —— 那三种都会让审核直接被拒。
struct LegalDocumentsSection: View {
    let links: LegalLinksResponse?
    /// 内置文案页推哪一篇。`nil` = 没推。
    @State private var openedFallback: LegalDocumentKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupedCardHeader(text: "法律条款")
            GroupedCard {
                ForEach(Array(LegalDocumentKind.allCases.enumerated()), id: \.element.id) { index, kind in
                    if index > 0 { GroupedCardDivider() }
                    LegalDocumentRow(kind: kind, destination: kind.destination(in: links)) { openedFallback = kind }
                }
            }
        }
        // 挂在整组上、不挂在行上：`navigationDestination` 放进行里不可靠（同空闲时间编辑页）。
        // iOS 16 没有 `navigationDestination(item:)`，用 isPresented 包一层。
        .navigationDestination(isPresented: Binding(
            get: { openedFallback != nil },
            set: { if !$0 { openedFallback = nil } }
        )) {
            if let openedFallback {
                LegalFallbackDocumentView(kind: openedFallback)
            }
        }
    }
}

private struct LegalDocumentRow: View {
    let kind: LegalDocumentKind
    let destination: LegalDocumentDestination
    let openFallback: () -> Void

    var body: some View {
        switch destination {
        case .remote(let url):
            // 外链交给系统浏览器：应用内 WebView 要额外处理加载失败、返回、离线，
            // 而这三种情况下审核员看到的都是空白页。系统浏览器至少会自己给出可理解的错误页。
            // 外链保持原来的「主题色文字、无箭头」：右箭头表示页内推页，而这里是跳浏览器。
            Link(destination: url) {
                SettingsRowLabel(title: kind.title, titleColor: AppColors.primary, showsChevron: false)
            }
            .accessibilityLabel(kind.title)
            .accessibilityHint("在浏览器中打开\(kind.title)")

        case .builtInFallback:
            // 不用 `NavigationLink`：它的标签文字被真机审计判「放大字号可能被裁」，
            // 普通按钮 + `navigationDestination` 推同一页就过了（记忆 `text-clipped-audit-trailing-fullwidth-paren` 第 2 条）。
            Button(action: openFallback) {
                SettingsRowLabel(title: kind.title)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(kind.title)
            .accessibilityHint("查看\(kind.title)")
        }
    }
}

// MARK: - Built-in Fallback Document

/// 「标题 + 分节 + 逐条正文」这一类告知页的通用渲染。
///
/// 原本只服务内置法律文案（`LegalFallbackCopy`），2026-09-10 起
/// `DispatchAlgorithmNoticeView`（算法推荐规定第十六条的显著告知）也走它。
/// **共用一个实现是有意的**：下面那条「每条 bullet 各自成为独立 VoiceOver 焦点」
/// 是合规约束不是排版偏好，复制一份意味着改一处时另一处静默漂移
/// （与 `ConsentDisclosureView` 的三个调用方同一条理由）。
///
/// 泛型 footer 沿用 `ConsentDisclosureView` 已有的写法：默认 `EmptyView`，
/// 需要页脚的调用方才传。
struct LegalFallbackDocumentView<Footer: View>: View {
    let document: LegalFallbackCopy.Document
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        List {
            Section {
                Text(document.notice)
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.textSecondary)
                    .accessibilityLabel(document.notice)
            }

            ForEach(document.sections) { section in
                Section {
                    // 每条单独成行而不是拼成一段：VoiceOver 才能逐条浏览、逐条重听。
                    // 拼成一段会被读屏当作一个整块念完，中途想回到某一条只能从头听。
                    ForEach(Array(section.bullets.enumerated()), id: \.offset) { _, bullet in
                        Text(bullet)
                            .font(AppFonts.body())
                            .foregroundColor(AppColors.textPrimary)
                            .accessibilityLabel(bullet)
                    }
                    // 第三方 SDK 的隐私政策要「用户可点击」（#355）。读屏念标题 + 「链接」，双击打开。
                    ForEach(Array(section.links.enumerated()), id: \.offset) { _, link in
                        Link(destination: link.url) {
                            Text(link.title)
                                .font(AppFonts.body())
                                .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .leading)
                        }
                        .accessibilityHint("在浏览器里打开")
                    }
                } header: {
                    Text(section.heading)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            footer()
        }
        .navigationTitle(document.title)
    }
}

extension LegalFallbackDocumentView where Footer == EmptyView {
    /// 内置法律文案页的原有入口，行为与改造前逐字一致。
    init(kind: LegalDocumentKind) {
        self.init(document: LegalFallbackCopy.document(for: kind), footer: { EmptyView() })
    }
}
