import Combine
import CoreLocation
import SwiftUI
import UIKit

// 跑步记录的两处地图（#823）：详情顶部通栏大图、列表每行 88pt 小图。共享组件的说明见 `RunRecordFitnessComponents.swift`。

// MARK: - 顶部通栏地图

/// 详情页照健身（#823 第二轮，负责人 11-07 装机反馈第 5 条）：地图固定在页面背后，内容在它上面滚。
/// 往上滑，头部和卡片盖上来，地图逐渐模糊、变暗（`RunRecordMapVeil`）；往回滑地图慢慢显现。
/// 速度和曲线照苹果健身录屏逐帧量出来的（`RunRecordHeroLayout.veil`）：上滑 70pt 已全糊，150pt 全暗，与地图多高无关。
/// 模糊是盖在地图上的材质层，不对 `MAMapView` 本身做 `.blur`（每帧重绘地图太耗电）。
/// 试过 `UIVisualEffectView` + `UIViewPropertyAnimator` 按进度驱动：系统的模糊动画非线性，进度很小画面就已糊掉一大半，
/// 负责人装机说「随便碰一下立马就没了」，所以换回按滚动量线性变化的材质透明度。
/// 跑者端「听这次跑步」在导航栏右侧，和返回键同一行（#830），不叠在地图上。
/// 路线只落在「安全框」里，不压导航栏、头部（负责人 11-07 第 8、11 条）：
/// 上 = 安全区顶（含导航栏）+ 16，下 = 头部实测高度 + 16，左右各 28。
struct RunRecordMapScrollPage<Header: View, Content: View>: View {
    let geometry: RunRouteGeometry
    let record: RunRecordResponse
    var highlight: VolunteerRunRecordContent.SplitRow?
    /// 地图整体的读屏描述。nil = 地图对读屏完全隐藏（描述在页面别处）。
    var mapAccessibilityLabel: String?
    /// 地图露出来那块的 id：`ScrollViewReader.scrollTo` 滚回这里地图就完全显现（陪跑员端点单段时用）。
    var topID: String?
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content

    @State private var headerHeight: CGFloat = 160
    /// 放在 `@State` 而不是 `@StateObject`：整页不订阅滚动位置，每帧只有遮罩那一层重画。
    @State private var scrolled = RunRecordScrollOffset()

    var body: some View {
        GeometryReader { proxy in
            let topInset = proxy.safeAreaInsets.top
            let edgePadding = RunRecordHeroLayout.routeInsets(topInset: topInset, headerHeight: headerHeight)
            let screenHeight = proxy.size.height + topInset + proxy.safeAreaInsets.bottom
            let mapHeight = max(screenHeight * 0.62, edgePadding.top + RunRecordHeroLayout.minimumRouteHeight + edgePadding.bottom)
            ZStack(alignment: .top) {
                RunRecordRouteMap(geometry: geometry, record: record, highlight: highlight, edgePadding: edgePadding)
                    .allowsHitTesting(false)
                    .frame(height: mapHeight)
                    .overlay {
                        // 渐变的终点 = 头部标题滑到导航栏下沿那一刻（负责人 11-07 装机：标题到顶时地图才该整个消失）。
                        RunRecordMapVeil(scrolled: scrolled, fadeDistance: max(mapHeight - headerHeight, topInset) - topInset)
                    }
                    .accessibilityHidden(true)
                ScrollView {
                    column(topInset: topInset, mapHeight: mapHeight)
                }
            }
            // 地图和内容都伸到导航栏下（照健身）；滚动后系统导航栏照常换上底色。
            .ignoresSafeArea(edges: .top)
        }
        .onPreferenceChange(RunRecordHeroHeaderHeightKey.self) { height in
            // 半个点以内的抖动不重新取景。
            if abs(height - headerHeight) > 0.5 { headerHeight = height }
        }
    }

    private func column(topInset: CGFloat, mapHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            // 地图露出来的那块：透明，滑动照常交给滚动视图。读屏描述挂在这里，跟着内容走。
            Color.clear
                .frame(height: max(mapHeight - headerHeight, topInset))
                // 直接读 `UIScrollView.contentOffset`：和手指同一帧，且已扣掉系统给内容留的顶部边距。
                // 旧做法读「内容块在滚动视图里的 minY」：装机录屏量出地图前 150pt 纹丝不动（minY 起点不是 0），然后在 90pt 内突然糊掉。
                .background(RunRecordScrollObserver { scrolled.value = $0 })
                .overlay(alignment: .top) { mapDescription(height: mapHeight - headerHeight - topInset, topInset: topInset) }
                .id(topID)
            header
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: RunRecordHeroHeaderHeightKey.self, value: proxy.size.height)
                    }
                )
                .readableContentColumn()
                // 渐变跟着头部走：滑动时头部下面始终垫着它，字不会直接压在地图上。
                .background(alignment: .bottom) {
                    RunRecordHeroGradient()
                        .frame(height: max(RunRecordHeroLayout.gradientMinHeight, headerHeight + 70))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            content
                .readableContentColumn()
                // 不透明的页底：卡片往上滑时把地图盖住。
                .background(AppColors.Flow.page)
        }
    }

    @ViewBuilder
    private func mapDescription(height: CGFloat, topInset: CGFloat) -> some View {
        if let mapAccessibilityLabel {
            // 地图本身不进无障碍树（标记不逐个暴露），整体描述挂在头部以上这块透明区上。
            Color.clear
                .frame(height: max(height, 44)) // guard:allow small-touch-target（读屏描述区，不是按钮）
                .padding(.top, topInset)
                .accessibilityElement()
                .accessibilityLabel(mapAccessibilityLabel)
                .accessibilityIdentifier("runRecordMapDescription")
        }
    }
}

/// 滚了多远（往上滑为正）。只给 `RunRecordMapVeil` 订阅。
@MainActor
final class RunRecordScrollOffset: ObservableObject {
    @Published var value: CGFloat = 0
}

/// 盖在固定地图上的那层：材质层的透明度跟着滚动量线性变大，同时被页底色一点点盖住。「减少透明度」打开时不用模糊、只变暗。
private struct RunRecordMapVeil: View {
    @ObservedObject var scrolled: RunRecordScrollOffset
    /// 头部标题从原位滑到导航栏下沿要走的距离。
    let fadeDistance: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let veil = RunRecordHeroLayout.veil(scrolled: scrolled.value, fadeDistance: fadeDistance)
        ZStack {
            // 页顶（blur 为 0）不放模糊层，免得静止看地图时系统也做模糊合成。
            if !reduceTransparency, veil.blur > 0 {
                Rectangle().fill(.thinMaterial).opacity(veil.blur)
            }
            AppColors.Flow.page.opacity(veil.dim)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 找到包着自己的 `UIScrollView`，把「滚了多远」（往上滑为正，0 = 静止在顶部）报出去。
private struct RunRecordScrollObserver: UIViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> RunRecordScrollObserverView { RunRecordScrollObserverView() }

    func updateUIView(_ view: RunRecordScrollObserverView, context: Context) {
        view.onChange = onChange
    }
}

final class RunRecordScrollObserverView: UIView {
    var onChange: ((CGFloat) -> Void)?
    private var observation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { attach() } else { observation = nil }
    }

    /// 沿着父视图往上找第一个 `UIScrollView`。找不到就不报（地图保持清晰，不会误糊）。
    func attach() {
        observation = nil
        var ancestor = superview
        while let current = ancestor, !(current is UIScrollView) { ancestor = current.superview }
        guard let scrollView = ancestor as? UIScrollView else { return }
        observation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scrollView, _ in
            self?.onChange?(RunRecordHeroLayout.scrolled(contentOffsetY: scrollView.contentOffset.y, adjustedTopInset: scrollView.adjustedContentInset.top))
        }
    }
}

/// 通栏地图的尺寸常量与路线取景框（负责人 11-07 第 11 条），抽成纯函数好让用例钉住四边。
enum RunRecordHeroLayout {
    static let gradientMinHeight: CGFloat = 230
    static let routeSideInset: CGFloat = 28
    static let routeGap: CGFloat = 16
    /// 标注图片以坐标为中心画（公里圆 20pt、休息 / 高亮胶囊约 22pt 高），取景只按折线外框算，四边再让出半个标注。
    static let annotationMargin: CGFloat = 12
    /// 取景框里至少留给路线的高度。大字号头部变高时地图跟着变高，路线不至于缩成一个点。
    static let minimumRouteHeight: CGFloat = 200

    /// 遮罩跟着「头部标题走到哪了」走，不用固定的 pt（负责人 11-07 装机：标题刚到屏幕三分之一处地图就白了，
    /// 应该标题到顶时才整个消失；录屏逐帧量苹果只当参考，滑动速度不同不能全信）。
    /// `progress` = 已滑距离 / 标题从原位到导航栏下沿的距离，0…1。变暗跟着 progress 线性变满；
    /// 模糊走得略快（progress 0.7 时满），先糊后白。往下拉过头（`scrolled` 为负）不加遮罩。
    static let blurFullAt: Double = 0.7

    static func veil(scrolled: CGFloat, fadeDistance: CGFloat) -> (blur: Double, dim: Double) {
        guard fadeDistance > 0 else { return (1, 1) }
        let progress = Double(min(max(scrolled / fadeDistance, 0), 1))
        return (blur: min(progress / blurFullAt, 1), dim: progress)
    }

    /// 滚了多远：偏移量加上系统给内容留的顶部边距（有的页面内容缩在导航栏下，静止时偏移是 -边距）。静止在顶部 = 0。
    static func scrolled(contentOffsetY: CGFloat, adjustedTopInset: CGFloat) -> CGFloat {
        contentOffsetY + adjustedTopInset
    }

    /// 上 = 安全区顶（含导航栏，跑者端的声音钮也在这一行里）+ 16；下 = 头部实测高度 + 16；左右 28；四边再加半个标注。
    static func routeInsets(topInset: CGFloat, headerHeight: CGFloat) -> UIEdgeInsets {
        UIEdgeInsets(
            top: topInset + routeGap + annotationMargin,
            left: routeSideInset + annotationMargin,
            bottom: headerHeight + routeGap + annotationMargin,
            right: routeSideInset + annotationMargin
        )
    }
}

private struct RunRecordHeroHeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// 透明 → 35% → 75% → 95% → 页底，缓动分布（负责人 11-07 第 9 条：「苹果会有一个比较好的渐变」）。
/// `Flow.page` 亮暗各一值，所以深浅两套是同一份写法。
struct RunRecordHeroGradient: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: AppColors.Flow.page.opacity(0), location: 0),
                .init(color: AppColors.Flow.page.opacity(0.35), location: 0.22),
                .init(color: AppColors.Flow.page.opacity(0.75), location: 0.48),
                .init(color: AppColors.Flow.page.opacity(0.95), location: 0.72),
                .init(color: AppColors.Flow.page, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - 列表小地图

/// 列表每行右侧 88pt 圆角小地图（负责人 11-07 第 1 条，方案 A）：真实高德、低饱和底图、不可交互、读屏隐藏。
/// 路线单色 `paceFast` + 近黑描边，起点绿点终点红点。画不出路线（没有点：超过 90 天留存期 / 后端没补算；
/// 或所有点重合：只跑了几秒）时显示浅灰底 + 跑步图标 —— 只画底块像图片加载失败（2026-10-03 试用反馈）。
/// 画不出真地图（`MapViewWrapper.showsPlaceholder`：缺 key、UI 测试关地图）时也用这块底：88pt 放不下占位图那几行字，
/// 字被截掉会让记录页审计报 Text clipped（#1062）。
struct RunRecordListMap: View {
    let points: [RunLatLng]?
    static let side: CGFloat = 88
    /// 起终点圆点以坐标为中心画，四边让出整个圆点再留几点空，整条路线都在 88pt 里（负责人 11-07 第二轮第 4 条）。
    static let routePadding: CGFloat = 16

    var body: some View {
        Group {
            if let points, RunRouteShape.hasExtent(points), !MapViewWrapper.showsPlaceholder {
                Self.map(points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) })
                    .allowsHitTesting(false)
            } else {
                ZStack {
                    AppColors.secondaryBackground
                    Image(systemName: "figure.run")
                        .font(.title2)
                        .foregroundColor(AppColors.textSecondary)
                }
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    /// 地图本身。抽成静态函数是为了单测能直接读缩放级别和中心：UI 测试构建默认关地图，截图用例又不断言。
    ///
    /// 🔴 缩放级别按路线外框和 88pt 见方算好再传进去（`RouteMapFraming`，#1004）。两条折线都**不标** `isPrimary`，
    /// 不走 `AMapContainer` 的自动取景：那套在小图上不生效，地图停在默认 15 级，只露出一段路线。
    /// 地图尺寸是固定的 `side`，所以不用 `GeometryReader` 量。
    static func map(_ coordinates: [CLLocationCoordinate2D]) -> MapViewWrapper {
        MapViewWrapper(
            centerCoordinate: RouteMapFraming.center(of: coordinates),
            showsUserLocation: false,
            annotations: endpoints(coordinates),
            polylines: [
                MapPolylineItem(id: "list-outline", coordinates: coordinates, routeStyle: .outline),
                // 单色「快」那一档：`fractions` 只有一个 0（同详情页没有配速采样时）。
                MapPolylineItem(id: "list-route", coordinates: coordinates, routeStyle: .pace(indexes: [], fractions: [0]))
            ],
            zoomLevel: RouteMapFraming.zoomLevel(fitting: coordinates, in: CGSize(width: side, height: side), padding: routePadding),
            tracksUserLocation: false,
            animatesCenterChanges: false,
            isDecorative: true,
            mutedBasemap: true
        )
    }

    private static func endpoints(_ coordinates: [CLLocationCoordinate2D]) -> [MapAnnotationItem] {
        guard let first = coordinates.first, let last = coordinates.last else { return [] }
        return [
            MapAnnotationItem(id: "list-start", coordinate: first, title: nil, subtitle: nil, kind: .runEndpoint(isStart: true, compact: true)),
            MapAnnotationItem(id: "list-end", coordinate: last, title: nil, subtitle: nil, kind: .runEndpoint(isStart: false, compact: true))
        ]
    }
}
