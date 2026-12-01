import SwiftUI

// MARK: - 跑步中 / 跑完了的页面骨架（两端共用）
//
// 盲人端 ⑦ 陪跑中 / ⑧ 已完成（#968）先做，陪跑员端跑步中 / 跑完了照同一套换（#972）。
// 2026-12-01 起改成整屏一种底色（定稿 `docs/ui/mockups/run-screen-fullbleed-20261201/`，色与尺寸见 `RunScreenStyle.swift`）：
// 不再有彩色卡和白卡，数字块（`BlindRunHeroCard`）直接压在页底上，下面的卡退成分隔线分开的行。
// 两端同一个骨架、同一个数字块，数字因此在两端、两屏都落在同一个位置。
//
// 🔴 这里的视图**一律不写 `accessibilityIdentifier`**，由调用方按端写字面量：
// 守卫 `stale-ui-test-identifier` 只认字面量调用形式，参数化会让它看不见（理由同 `OrderFlowBottomActions.Owner`）。

/// 顶栏 → 可滚动的一列（标题、数字块、调用方的行）→ 底栏。
struct RunCardsScaffold<TopBar: View, Header: View, Content: View>: View {
    /// 行与行的间距：陪跑中 14，已完成 10。标题到数字块两屏都是 14，数字因此在同一个位置。
    let gap: CGFloat
    /// 「跑完了」那一屏：强调色用绿。
    var isFinished = false
    let topBar: TopBar
    let bottom: OrderFlowBottomActions
    /// 跑步中：标题下面的内容在剩下的高度里竖直居中（装机后负责人嫌「挤」：内容原来全堆在上面，下面空四成）。
    /// 跑完了内容多，照旧从上往下排。
    var centersContent = false
    /// 点内容下面的空白 = 按一次主按钮。`nil` = 空白不可点。
    var onTapBlank: (() -> Void)?
    let header: Header
    /// 数字块及以下的全部行、结果面。
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: gap) {
                        header
                            .padding(.bottom, BlindRunCardsMetrics.runningGap - gap)
                        // 上面两份、下面一份：底栏自带一截内边距，对半分时看起来下面空得多（真机量：上约 64pt、下约 155pt）。
                        if centersContent {
                            Spacer(minLength: 0)
                            Spacer(minLength: 0)
                        }
                        content()
                        // 有可点空白时它本身会撑满剩下的高度，当作下面那一份，不再另加。
                        if centersContent && onTapBlank == nil { Spacer(minLength: 0) }
                        blankArea
                    }
                    .padding(.horizontal, BlindRunCardsMetrics.pagePadding)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                    .readableContentColumn()
                }
            }
            bottom
        }
        .background(RunScreenPalette.page.ignoresSafeArea())
        .environment(\.runScreenFlat, true)
        .environment(\.runScreenFinished, isFinished)
    }

    /// 内容与主按钮之间剩下的那一截。主按钮样子不变，可点范围扩到这里（盲人 v8 DECISION「版式」）。
    /// 对读屏隐藏：读屏用户走主按钮本身，这里再给一个元素只是多划一下。
    @ViewBuilder
    private var blankArea: some View {
        if let onTapBlank {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: onTapBlank)
                .accessibilityHidden(true)
        }
    }
}

/// 标题一行，下面最多一行灰字。只管样子；读屏合成、念法、identifier、焦点都由调用方挂。
/// 2026-12-01 装机后去掉了两个头像和连绳（负责人：「视觉上看起来有点奇怪」），对方名字平时不上屏。
///
/// 第二行什么时候有：
/// - 跑步中、对方位置正常：没有；
/// - 跑步中、收不到对方位置：「● 定位信号弱」（提示条同一时刻只有一条，这一行保证这件事总看得见）；
/// - 暂停（给了 `note`）：「暂停期间不计志愿时长」；
/// - 跑完了（没给 `isLocationFresh`）：`companion`，即「和李*一起 · 今天 7:02–7:44」。
struct RunCardsHeader: View {
    let title: String
    /// 跑完了那一屏的第二行。跑步中不上屏。
    let companion: String
    /// 非 `nil` = 跑步中。
    var isLocationFresh: Bool?
    /// 暂停时的第二行（「暂停期间不计志愿时长」）。
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .flowFont((28, .bold, .title), monospacedDigit: true)
                .foregroundColor(RunScreenPalette.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            secondLine
                .flowFont(FlowV2Fonts.subhead())
                .foregroundColor(RunScreenPalette.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var secondLine: some View {
        if let note {
            Text(note).fixedSize(horizontal: false, vertical: true)
        } else if let isLocationFresh {
            if !isLocationFresh {
                HStack(spacing: 6) {
                    Circle()
                        .fill(AppColors.warning)
                        .frame(width: FlowMetrics.locationDotDiameter, height: FlowMetrics.locationDotDiameter)
                    Text(BlindRunCopy.locationStale)
                }
            }
        } else {
            Text(companion).fixedSize(horizontal: false, vertical: true)
        }
    }
}
