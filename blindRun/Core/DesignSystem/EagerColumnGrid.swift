import SwiftUI

/// 等宽多列的格子，**全部常驻渲染**，用来代替几个到几十个格子的 `LazyVGrid`。
///
/// 为什么不用 `LazyVGrid`：真机整页审计 `.dynamicType` 会把字号放大后重排，被挤出屏幕的格子懒加载容器不渲染，
/// 那几格的字就被判「改不了字号」，而最大字号截图里字明明放大了。#697 徽章墙验过红绿：只换成 `VStack` + 每行 `HStack`
/// 就转绿、排版不变（记忆 `list-rows-false-dynamic-type-audit`）。求助中心方格（#688）、约跑页钟点胶囊（#906）是同一形状。
///
/// 末行不满时补空位，列宽与上面几行对齐 —— 与 `LazyVGrid` 的 `.flexible()` 列同一排法。
struct EagerColumnGrid<Item, ID: Hashable, Cell: View>: View {
    let items: [Item]
    let id: KeyPath<Item, ID>
    let columns: Int
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8
    /// 同一排里高矮不一的格子怎么对齐。`LazyVGrid` 的 `GridItem` 默认是居中。
    var rowAlignment: VerticalAlignment = .center
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        let perRow = max(1, columns)
        let rows = stride(from: 0, to: items.count, by: perRow).map { Array(items[$0..<min($0 + perRow, items.count)]) }
        VStack(spacing: verticalSpacing) {
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(alignment: rowAlignment, spacing: horizontalSpacing) {
                    ForEach(rows[rowIndex], id: id) { item in
                        cell(item)
                            .frame(maxWidth: .infinity)
                    }
                    ForEach(rows[rowIndex].count..<perRow, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
            }
        }
    }
}
