import SwiftUI

// 星火页的范围按钮与卡片。只用 SwiftUI，不碰 UIKit：截图对照时能在 Mac 上单独渲染。

// MARK: - 三个范围

/// 「附近 / 本市 / 全国」。看得见的是一条 44pt 高的胶囊，能点的高度盲人端 64pt。
/// 最大字号时三个字排不下一行，改成竖排（陪跑员端同样不封顶，只是不为它测 AX5）。
struct XinghuoScopePicker: View {
    let selection: XinghuoScope
    let hitHeight: CGFloat
    let onSelect: (XinghuoScope) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let visualHeight: CGFloat = 44

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(XinghuoScope.allCases) { scope in
                let isSelected = scope == selection
                Button {
                    onSelect(scope)
                } label: {
                    Text(scope.title)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .foregroundColor(isSelected ? .white : AppColors.Flow.secondaryText)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(isSelected ? AppColors.Flow.navy : .clear))
                        .frame(minHeight: hitHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityHint(isSelected ? "" : "轻点两下，换到\(scope.title)的人数")
                .accessibilityIdentifier("xinghuoScope\(scope.rawValue)")
            }
        }
        .padding(.horizontal, 3)
        .background(
            RoundedRectangle(cornerRadius: Self.visualHeight / 2, style: .continuous)
                .fill(AppColors.Flow.surface)
                .padding(.vertical, max(0, (hitHeight - Self.visualHeight) / 2))
                .flowCardShadow()
        )
    }
}

// MARK: - 卡片

struct XinghuoCardView: View {
    let card: XinghuoCard
    /// 「全部 N 个区 ›」能点的高度：盲人端 64pt，陪跑员端 44pt。
    let buttonHitHeight: CGFloat

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 点了「全部 N 个区 ›」：卡片里列完整排行。换范围、换陪跑员 / 跑者时卡片整张重建（`XinghuoMapView` 的 `.id`），回到收起。
    @State private var showsAll: Bool

    /// `showsAll`：一打开就是展开的（预览和截图用；页面里总是从收起开始）。
    init(card: XinghuoCard, buttonHitHeight: CGFloat = 44, showsAll: Bool = false) {
        self.card = card
        self.buttonHitHeight = buttonHitHeight
        _showsAll = State(initialValue: showsAll)
    }

    var body: some View {
        if let ranking = card.ranking {
            rankingCard(ranking)
        } else {
            summaryCard
        }
    }

    /// 本市 / 全国（设计稿 v3）：一句结论 + 排行条。读屏：结论一个元素，排行每一行一个元素，底下一行一个元素，可以逐个听。
    private func rankingCard(_ ranking: XinghuoCard.Ranking) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text(card.eyebrow)
                    .font(.footnote)
                    .foregroundColor(AppColors.Flow.secondaryText)
                Text(card.headline)
                    .font(.title3.bold())
                    .foregroundColor(AppColors.Flow.primaryText)
                if let detail = card.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundColor(AppColors.Flow.secondaryText)
                }
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 2) {
                ForEach(showsAll ? ranking.all : ranking.rows, id: \.area.adcode) { row in
                    XinghuoRankRowView(row: row, ranking: ranking)
                }
            }
            .padding(.top, 4)
            if card.footer != nil || ranking.showAllTitle != nil {
                Divider().padding(.top, 4)
                footerRow(ranking)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(AppColors.Flow.surface))
        .flowCardShadow()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("xinghuoCard")
    }

    /// 底下一行：左边是同行 / 全国总数的小字，右边是「全部 N 个区 ›」。最大字号时上下排。
    private func footerRow(_ ranking: XinghuoCard.Ranking) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            if let footer = card.footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundColor(AppColors.Xinghuo.ropeText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let title = ranking.showAllTitle {
                Button {
                    // 减弱动态效果时不做展开动画，直接换成完整排行。
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { showsAll.toggle() }
                } label: {
                    Text(showsAll ? XinghuoCopy.collapseTitle : "\(title) ›")
                        .font(.footnote.bold())
                        .foregroundColor(AppColors.Xinghuo.highlight)
                        .frame(minHeight: buttonHitHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsAll ? XinghuoCopy.collapseTitle : title)
                .accessibilityHint(showsAll ? "" : XinghuoCopy.showAllHint)
                .accessibilityIdentifier("xinghuoShowAll")
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(card.eyebrow)
                .font(.footnote)
                .foregroundColor(AppColors.Flow.secondaryText)
            headline
            if let detail = card.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundColor(AppColors.Flow.secondaryText)
            }
            if let rope = card.rope {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    XinghuoRopeGlyph()
                        .stroke(AppColors.Xinghuo.ropeText, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 22, height: 9)
                    Text(rope)
                        .font(.footnote)
                        .foregroundColor(AppColors.Xinghuo.ropeText)
                }
                .padding(.top, 4)
            }
            if !card.tiles.isEmpty {
                tiles.padding(.top, 6)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(AppColors.Flow.surface))
        .flowCardShadow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.spokenLabel)
        .accessibilityIdentifier("xinghuoCard")
    }

    @ViewBuilder
    private var headline: some View {
        if let number = card.number {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
            layout {
                XinghuoRollingNumber(value: number)
                    .font(.largeTitle.weight(.heavy).monospacedDigit())
                    .foregroundColor(AppColors.Flow.primaryText)
                Text(card.headline)
                    .font(.title3.bold())
                    .foregroundColor(AppColors.Flow.primaryText)
            }
        } else {
            Text(card.headline)
                .font(.title3.bold())
                .foregroundColor(AppColors.Flow.primaryText)
        }
    }

    private var tiles: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            ForEach(card.tiles, id: \.label) { tile in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tile.label)
                        .font(.footnote)
                        .foregroundColor(AppColors.Flow.secondaryText)
                    Text(tile.value.formatted(.number))
                        .font(.title2.weight(.heavy).monospacedDigit())
                        .foregroundColor(tile.tone == .volunteer ? AppColors.Xinghuo.volunteerNumber : AppColors.Xinghuo.runnerNumber)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AppColors.Flow.surfaceSubtle))
            }
        }
    }
}

/// 卡片里「正在同行」那一行前面的小绳子：一根下垂的弧，和地图上的绳同一个形状。
struct XinghuoRopeGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // 控制点压到框外一倍高，弧的最低点才正好落在底边上（二次曲线中点下垂一半）。
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.minY + rect.height * 2))
        return path
    }
}

/// 主角数字从 0 滚到实际值（设计稿「进页面」：一次，约 0.6 秒）。之后数字变了从旧值滚到新值。
/// 减弱动态效果时直接显示。
struct XinghuoRollingNumber: View {
    let value: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    static let duration = 0.6

    var body: some View {
        // 减弱动态效果时直接显示真值，不经过 0（否则第一帧闪一个「0」）。
        XinghuoNumberText(value: reduceMotion ? Double(value) : shown)
            .onAppear { roll(to: value) }
            .onChange(of: value) { roll(to: $0) }
    }

    private func roll(to target: Int) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: Self.duration)) { shown = Double(target) }
    }
}

struct XinghuoNumberText: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(Int(value.rounded()).formatted(.number))
    }
}
