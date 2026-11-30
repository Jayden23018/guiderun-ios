import SwiftUI

// 星火页「本市」「全国」的胶囊开关和排行行（设计稿 v3）。只用 SwiftUI，Mac 上能单独渲染截图。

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

// MARK: - 排行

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
