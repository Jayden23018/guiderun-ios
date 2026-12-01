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

/// 顶栏 → 可滚动的一列（连绳标题、数字块、调用方的行）→ 底栏。
struct RunCardsScaffold<TopBar: View, Header: View, Content: View>: View {
    /// 行与行的间距：陪跑中 14，已完成 10。标题到数字块两屏都是 14，数字因此在同一个位置。
    let gap: CGFloat
    /// 「跑完了」那一屏：暗色页底偏绿，强调色用绿。
    var isFinished = false
    let topBar: TopBar
    let bottom: OrderFlowBottomActions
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
                        content()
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
        .background(RunScreenPalette.page(isFinished: isFinished).ignoresSafeArea())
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

/// 「我 ～ 对方」连绳 + 右边两行字。只管样子；读屏合成、念法、identifier、焦点都由调用方挂。
///
/// 两行字怎么排：
/// - 跑步中：「和李*一起」/「● 定位正常」；
/// - 暂停（给了 `note`）：「已暂停 · 18:32」/「暂停期间不计志愿时长」；
/// - 跑完了（没给 `isLocationFresh`）：「跑完了」/「和李*一起 · 今天 7:02–7:44」。
struct RunCardsHeader: View {
    let title: String
    /// 「和李*一起」。屏幕上用掩码名。
    let companion: String
    /// 非 `nil` = 跑步中，第二行是「● 定位正常 / 定位信号弱」。
    var isLocationFresh: Bool?
    /// 暂停时的第二行（「暂停期间不计志愿时长」）。
    var note: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var showsCompanionFirst: Bool { isLocationFresh != nil && note == nil }

    /// 连绳右边那个头像里的字：「和李*一起」里对方名字的第一个字，取不到就用「陪」。
    static func partnerInitial(companion: String) -> String {
        let name = companion.hasPrefix("和") ? companion.dropFirst() : Substring(companion)
        return name.first.map(String.init) ?? "陪"
    }

    var body: some View {
        // 最大字号下两行字排到连绳下面，不并排。
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            RunTetherMark(
                partnerInitial: Self.partnerInitial(companion: companion),
                isLinked: note == nil && isLocationFresh != false
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(showsCompanionFirst ? companion : title)
                    .flowFont((18, .bold, .headline), monospacedDigit: true)
                    .foregroundColor(RunScreenPalette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                secondLine
                    .flowFont(FlowV2Fonts.subhead())
                    .foregroundColor(RunScreenPalette.label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var secondLine: some View {
        if let note {
            Text(note).fixedSize(horizontal: false, vertical: true)
        } else if let isLocationFresh {
            HStack(spacing: 6) {
                Circle()
                    .fill(isLocationFresh ? AppColors.success : AppColors.warning)
                    .frame(width: FlowMetrics.locationDotDiameter, height: FlowMetrics.locationDotDiameter)
                Text(isLocationFresh ? BlindRunCopy.locationFresh : BlindRunCopy.locationStale)
            }
        } else {
            Text(companion).fixedSize(horizontal: false, vertical: true)
        }
    }
}
