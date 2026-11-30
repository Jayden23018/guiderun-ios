import SwiftUI

// MARK: - 常用地点列表（#817 定稿屏 ⑤）

/// 「默认出发地点 › 全部 N 个常用地点 ›」进来的完整列表，照苹果地图「9 Places ›」点进去的那一页。
///
/// - 点一行 = 设为默认出发地点（和资料库里点圆同一个动作：朗读并回首页）。
/// - 向左滑删除；读屏用户上下轻扫选「删除」操作（`swipeActions` 自动带出）。
///   **不弹二次确认**：iOS 左滑删除的惯例，删错了重新收藏一次即可，代价小（定稿说明）。
/// - 删掉的是默认地点时，自动改回当前定位并朗读。
///
/// 用系统 `List`：原生左滑删除只有它有。代价是分组圆角是系统的（约 10pt），不是稿上的 22pt。
struct BlindFavoritePlaceListPage: View {
    let places: [ResolvedPlace]
    let defaultID: String?
    let onSelect: (ResolvedPlace) -> Void
    let onDelete: (ResolvedPlace) -> Void

    var body: some View {
        List {
            Section {
                if places.isEmpty {
                    Text(BlindStartPlaceCopy.listEmpty)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .leading)
                        .accessibilityIdentifier("blindFavoritePlaceListEmpty")
                }
                ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                    row(place, index: index)
                }
            } header: {
                BlindStartPlaceSectionHeader(title: BlindStartPlaceCopy.listHeader(count: places.count))
                    .textCase(nil)
            } footer: {
                GroupedCardFootnote(text: BlindStartPlaceCopy.listFootnote)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColors.Flow.page)
        // 容器 identifier 会向下盖掉每行的 identifier，先 `.contain`（记忆 accessibility-identifier-overwrites-children）。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blindFavoritePlaceList")
        .navigationTitle(BlindStartPlaceCopy.listTitle)
        .navigationBarTitleDisplayMode(.inline)
        // 二级页藏标签栏（记忆 tab-bar-clips-the-last-line-of-secondary-pages）。
        .toolbar(.hidden, for: .tabBar)
    }

    private func row(_ place: ResolvedPlace, index: Int) -> some View {
        let isDefault = place.id == defaultID
        let address = place.addressText.nilIfBlank
        return Button { onSelect(place) } label: {
            BlindFavoritePlaceRowLabel(
                title: place.title,
                // 从「最近跑过」收藏的没有地址，只显示名字（定稿说明）。
                subtitle: address,
                icon: .favorite(title: place.title),
                isSelected: false,
                prominent: true,
                showsDefaultBadge: isDefault
            )
        }
        .buttonStyle(.plain)
        // 读屏合并只做在按钮这一层；左滑删除挂在外层的行上，读屏才能把它当「删除」操作带出来。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([place.title, address] + [isDefault ? BlindStartPlaceCopy.defaultSpoken : nil])
                .compactMap { $0 }
                .joined(separator: "，")
        )
        .accessibilityHint(isDefault ? "" : BlindStartPlaceCopy.setDefaultHint)
        .accessibilityAddTraits(isDefault ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("blindFavoritePlaceListRow_\(index)")
        .listRowInsets(EdgeInsets())
        .listRowBackground(AppColors.Flow.surface)
        // 分隔线照苹果从图标左缘画起，不是从文字起点。
        .alignmentGuide(.listRowSeparatorLeading) { _ in BlindFavoritePlaceRowLabel.dividerInset }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { onDelete(place) } label: {
                Text(BlindStartPlaceCopy.delete)
            }
            .tint(Color(uiColor: UIColor(rgb: 0xC4281C)))
        }
    }
}

/// 列表页的路由外壳：点一行写默认、朗读、回首页；删除先删云端（#648）再朗读，留在本页。
/// 删不掉时这一行留在列表里，念出原因并弹提示。
struct BlindFavoritePlaceListRoute: View {
    @ObservedObject var favoritePlaces: FavoritePlaceStore
    @Binding var path: [BlindRunnerRoute]
    @EnvironmentObject private var speechService: SpeechService

    var body: some View {
        BlindFavoritePlaceListPage(
            places: favoritePlaces.places,
            defaultID: favoritePlaces.defaultPlace?.id,
            onSelect: { place in
                let didSave = favoritePlaces.setDefaultPlace(place)
                speechService.speak(didSave ? BlindStartPlaceCopy.changed(to: place.title) : BlindStartPlaceCopy.saveFailed)
                path.removeAll()
            },
            onDelete: { place in
                Task { await delete(place) }
            }
        )
        .favoritePlaceWriteFailureAlert(favoritePlaces)
    }

    private func delete(_ place: ResolvedPlace) async {
        switch await favoritePlaces.remove(id: place.id) {
        case .removed(let wasDefault):
            speechService.speak(BlindStartPlaceCopy.deleted(place.title, wasDefault: wasDefault))
        case .notFound:
            break // 已经不在列表里了（比如刚被拉取换掉），没有可删的
        case .busy:
            speechService.speak(BlindStartPlaceCopy.busy)
        case .abandoned:
            break // 已登出或换号，页面不在了
        case .failed(let reason):
            BlindFavoritePlaceAdoption.reportWriteFailure(
                BlindStartPlaceCopy.notDeleted(place.title, reason: reason),
                store: favoritePlaces,
                speech: speechService
            )
        }
    }
}

extension View {
    /// 收藏、删除没成功时的提示弹窗。朗读由调用方做（`BlindFavoritePlaceAdoption.reportWriteFailure`），
    /// 这里只管屏幕上那一份：同紧急联系人页「紧急联系人提示」的做法。
    func favoritePlaceWriteFailureAlert(_ store: FavoritePlaceStore) -> some View {
        alert(
            BlindStartPlaceCopy.failureAlertTitle,
            isPresented: Binding(
                get: { store.writeFailureMessage != nil },
                set: { if !$0 { store.writeFailureMessage = nil } }
            )
        ) {
            Button(BlindStartPlaceCopy.failureAlertDismiss, role: .cancel) {}
        } message: {
            Text(store.writeFailureMessage ?? "")
        }
    }
}
