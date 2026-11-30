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

// MARK: - 陪跑员 / 跑者

/// 右上角两个胶囊「陪跑员 86」「跑者 23」：既是总数，也是开关（负责人 2026-11-30 第 3 条）。点「跑者」后地图、图例、排行条换成蓝色。
/// 看得见的胶囊 34pt 高，能点的高度和范围按钮一样（盲人端 64pt）。
struct XinghuoMetricPicker: View {
    let selection: XinghuoMetric
    let volunteers: Int
    let runners: Int
    let hitHeight: CGFloat
    let onSelect: (XinghuoMetric) -> Void

    var body: some View {
        HStack(spacing: 6) {
            chip(.volunteers, count: volunteers)
            chip(.runners, count: runners)
        }
        // 胶囊按字的宽度排，不被标题挤窄（挤窄时描边两头被切平）。
        .fixedSize(horizontal: true, vertical: false)
    }

    private func chip(_ metric: XinghuoMetric, count: Int) -> some View {
        let isSelected = metric == selection
        let tone = metric == .volunteers ? AppColors.Xinghuo.volunteerNumber : AppColors.Xinghuo.runnerNumber
        return Button {
            onSelect(metric)
        } label: {
            HStack(spacing: 5) {
                Circle().fill(tone).frame(width: 7, height: 7)
                Text(XinghuoCopy.metricChip(metric, count: count))
                    .font(.footnote.weight(isSelected ? .bold : .regular))
                    .foregroundColor(isSelected ? tone : AppColors.Flow.secondaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(AppColors.Flow.surface)
                    .overlay(Capsule().strokeBorder(isSelected ? tone : .clear, lineWidth: 1.5))
            )
            .frame(minHeight: hitHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(isSelected ? "" : XinghuoCopy.metricChipHint(metric))
        .accessibilityIdentifier("xinghuoMetric-\(metric.rawValue)")
    }
}

// MARK: - 卡片

struct XinghuoCardView: View {
    let card: XinghuoCard

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
                ForEach(ranking.rows, id: \.area.adcode) { row in
                    XinghuoRankRowView(row: row, ranking: ranking)
                }
            }
            .padding(.top, 4)
            if let footer = card.footer {
                Divider().padding(.top, 4)
                Text(footer)
                    .font(.footnote)
                    .foregroundColor(AppColors.Xinghuo.ropeText)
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

/// 排行的一行：名次、名字（你所在的加「你」标记、加底色）、条、人数、另一种人的人数。
/// 条从 0 伸到实际长度（约 0.7 秒，和地图上色同时）；减弱动态效果时直接是实际长度。
struct XinghuoRankRowView: View {
    let row: XinghuoRankRow
    let ranking: XinghuoCard.Ranking

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    static let growDuration = 0.7

    private var metric: XinghuoMetric { ranking.metric }
    private var isMine: Bool { row.area.adcode == ranking.mine }
    private var isHighlighted: Bool { isMine || row.area.adcode == ranking.selected }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        layout {
            HStack(spacing: 8) {
                Text("\(row.rank)")
                    .font(.footnote.monospacedDigit())
                    .foregroundColor(AppColors.Flow.secondaryText)
                Text(row.area.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.Flow.primaryText)
                    .lineLimit(1)
                if isMine {
                    Text("你")
                        .font(.footnote.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .background(Capsule().fill(AppColors.Flow.navy))
                }
            }
            .layoutPriority(1)
            bar
            HStack(spacing: 8) {
                Text(row.area.count(metric).formatted(.number))
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundColor(AppColors.Flow.primaryText)
                Text(otherText)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(otherColor)
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isHighlighted ? AppColors.Flow.surfaceSubtle : .clear))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(XinghuoCopy.rowLabel(row, metric: metric, isMine: isMine))
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: Self.growDuration)) { grown = true }
        }
    }

    /// 条长 = 人数 / 第一名人数，最短 4%（1 个人也看得见）。
    private var bar: some View {
        let share = max(0.04, Double(row.area.count(metric)) / Double(max(ranking.maxCount, 1)))
        let colors = metric == .volunteers
            ? [AppColors.Xinghuo.volunteerBarStart, AppColors.Xinghuo.volunteerBarEnd]
            : [AppColors.Xinghuo.runnerBarStart, AppColors.Xinghuo.runnerBarEnd]
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AppColors.Flow.surfaceSubtle)
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * CGFloat(grown || reduceMotion ? share : 0))
            }
        }
        .frame(height: 8)
        .frame(minWidth: 40, maxWidth: .infinity)
    }

    private var otherText: String {
        let other = row.area.count(metric.other)
        return other > 0 ? "\(metric.other.noun) \(other.formatted(.number))" : "—"
    }

    private var otherColor: Color {
        guard row.area.count(metric.other) > 0 else { return AppColors.Flow.secondaryText }
        return metric.other == .volunteers ? AppColors.Xinghuo.volunteerNumber : AppColors.Xinghuo.runnerNumber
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
