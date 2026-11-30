import CoreGraphics

/// 本市区名和人数、全国省名放在哪里（纯计算，不碰 SwiftUI，单测直接用）。画字在 `XinghuoScene.drawRegionLabels`。
enum XinghuoLabelLayout {
    struct Item {
        let code: String
        /// 当前这种人（陪跑员 / 跑者）的人数。人多的先占位。
        let count: Int
        /// 区里放字的那一点（区界最大一块的重心）。
        let anchor: CGPoint
        /// 你所在的、点中的：始终写。
        let isForced: Bool
        let nameSize: CGSize
        /// 不写人数（全国、0 人）时为 `.zero`。
        let countSize: CGSize
        /// 这个区 / 省在屏幕上的外接框。你所在的字挪开时优先留在框里（全国「你在深圳」很宽，挪到右边会落进海里）。
        var bounds: CGRect = .null
    }

    struct Placed: Equatable {
        let code: String
        /// 名字和人数各自的中心。区太小、两行放不下时只写人数，`namePoint` 为 nil。
        let namePoint: CGPoint?
        let countPoint: CGPoint?
        let frame: CGRect
    }

    /// 人数从多到少占位（你所在的、点中的排最前），挤不下就依次试：只写人数、往上挪半行、往下挪半行，都不行才省掉。
    /// 你所在的区的字压到「你」的点时挪到点的旁边，挑挡住人多的邻区最少的那一边（上、右、左、下）。
    /// `within` 是地图的可见区域（标题和卡片之间）：字要整个落在里面，不然会写到标题、范围切换或图例底下。你所在的、点中的不受这条限制。
    static func place(_ items: [Item], avoiding avoid: CGRect?, within: CGRect? = nil) -> [Placed] {
        let ordered = items.sorted { lhs, rhs in lhs.isForced != rhs.isForced ? lhs.isForced : lhs.count > rhs.count }
        // 其余各区字的理想位置：挑你所在区的字往哪边挪时，尽量别压到人多的区。
        let others = ordered.filter { !$0.isForced && $0.count > 0 }.map { ($0.count, fullRect($0, at: $0.anchor)) }
        var taken: [CGRect] = []
        var placed: [Placed] = []
        for item in ordered {
            let full = fullRect(item, at: item.anchor)
            let choice: (rect: CGRect, showsName: Bool)?
            if item.isForced {
                if let avoid, full.intersects(avoid) {
                    let sides = besides(avoid, size: full.size)
                    let inside = sides.filter { item.bounds.contains(CGPoint(x: $0.midX, y: $0.midY)) }
                    let best = (inside.isEmpty ? sides : inside).min { blocked($0, by: others, taken: taken) < blocked($1, by: others, taken: taken) } ?? full
                    choice = (best, true)
                } else {
                    choice = (full, true)
                }
            } else {
                let shift = full.height / 2 + 2
                var tries: [(CGRect, Bool)] = [(full, true)]
                if item.countSize != .zero {
                    tries.append((CGRect(x: item.anchor.x - item.countSize.width / 2, y: item.anchor.y - item.countSize.height / 2,
                                         width: item.countSize.width, height: item.countSize.height), false))
                }
                tries += [(full.offsetBy(dx: 0, dy: -shift), true), (full.offsetBy(dx: 0, dy: shift), true)]
                choice = tries.first { rect, _ in
                    (within?.contains(rect) ?? true) && !(avoid?.intersects(rect) ?? false)
                        && !taken.contains { $0.intersects(rect.insetBy(dx: -2, dy: -1)) }
                }
            }
            guard let choice else { continue }
            taken.append(choice.rect)
            let rect = choice.rect
            let hasCount = item.countSize != .zero
            placed.append(Placed(
                code: item.code,
                namePoint: choice.showsName ? CGPoint(x: rect.midX, y: rect.minY + item.nameSize.height / 2) : nil,
                countPoint: hasCount ? CGPoint(x: rect.midX, y: rect.maxY - item.countSize.height / 2) : nil,
                frame: rect
            ))
        }
        return placed
    }

    private static func fullRect(_ item: Item, at point: CGPoint) -> CGRect {
        let width = max(item.nameSize.width, item.countSize.width)
        let height = item.nameSize.height + item.countSize.height
        return CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
    }

    /// 「你」的点上、右、左、下四个位置（按这个先后，同样好时取前面的）。
    private static func besides(_ avoid: CGRect, size: CGSize) -> [CGRect] {
        [
            CGRect(x: avoid.midX - size.width / 2, y: avoid.minY - size.height - 2, width: size.width, height: size.height),
            CGRect(x: avoid.maxX + 3, y: avoid.midY - size.height / 2, width: size.width, height: size.height),
            CGRect(x: avoid.minX - 3 - size.width, y: avoid.midY - size.height / 2, width: size.width, height: size.height),
            CGRect(x: avoid.midX - size.width / 2, y: avoid.maxY + 2, width: size.width, height: size.height),
        ]
    }

    /// 放在这里会挡住多少人：压到的其余各区理想位置的人数之和；压到已经写了的字时算最差。
    private static func blocked(_ rect: CGRect, by others: [(count: Int, rect: CGRect)], taken: [CGRect]) -> Int {
        if taken.contains(where: { $0.intersects(rect) }) { return .max }
        return others.filter { $0.rect.intersects(rect) }.reduce(0) { $0 + $1.count }
    }
}
