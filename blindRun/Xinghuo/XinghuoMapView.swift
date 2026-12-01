import CoreLocation
import SwiftUI
import UIKit

/// 星火页（设计稿 v2，负责人 2026-11-29 批准）：身边、本市、全国此刻有多少人在陪跑。两端共用一个组件，
/// 差别只在附近那一档的说法（`XinghuoCopy`）。设计稿在 `docs/ui/mockups/xinghuo-presence-20261129/`。
///
/// 三个范围：附近 = 真实高德地图上的柔光（哪一片人多）加「绳」（正在同行的一对，示意）；
/// 本市 = 各区真实轮廓按人数分四档上色；全国 = 各省按人数分四档上色（设计稿 v3，负责人 2026-11-30 定稿，不再立光柱）。
/// 右上角「陪跑员 / 跑者」两个胶囊切换两种人。跟随系统明暗。
///
/// 画法：三档的底图都是高德。全国在底图上盖一块蒙版，只露出中国（负责人 2026-11-30：全国也要真实地图，只显示中国）。
/// 本市和全国的色块是地图自己的多边形（`XinghuoRegionMap`），和底图同一帧画出来；附近的光团、各档的名字和「你」的点
/// 由 `XinghuoScene` 用 Canvas 画。附近不可拖；本市、全国单指拖动、双指缩放（`XinghuoMapGestures`），
/// 镜头（`XinghuoCamera`）由我们自己算，地图跟着它走，Canvas 用同一个投影。
/// 取舍理由见 OpenSpec `redesign-xinghuo-presence-map`（backend#378）。
///
/// 读屏：地图整层隐藏。第一个元素是标题那一行，念的是一句完整的摘要（`XinghuoViewModel.summary`）；
/// 之后是陪跑员 / 跑者两个胶囊（本市、全国才有）、三个范围按钮、「回到原位」（拖过、缩放过才有），再之后是卡片；本市和全国的排行每一行是一个元素，可以逐个听。
struct XinghuoMapView: View {
    let role: UserRole

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var locationService: LocationService
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // 下面几个不设 private：镜头那一段在 `XinghuoMapView+Camera.swift`（文件行数上限）。
    @StateObject var viewModel = XinghuoViewModel()
    @State private var isVisible = false
    @State private var transition = Transition(from: .nearby, to: .nearby, start: .distantPast, fromProgress: 0)
    /// 减弱动态效果时，过渡结束后要让时间线停下：这个值一变，视图重算、`isAnimating` 读到 false。
    @State private var settledTransition = Date.distantPast
    @State private var entryStart: Date?
    /// 高德回报的「每点多少米」，每档一张地图各记各的，按缩放级别记：换了缩放（3 公里 ↔ 10 公里）旧值就不能用。
    @State var reportedScales: [XinghuoScope: ReportedScale] = [:]
    /// 本市 / 全国拖过、缩放过之后的镜头。没动过时没有这一项：镜头跟着初始镜头走（区界查完、卡片变高时自己重算）。
    @State var movedCameras: [XinghuoScope: XinghuoCamera] = [:]
    /// 「回到原位」「看全国」的飞行（减弱动态效果时没有，直接跳过去）。
    @State var flight: CameraFlight?
    /// 全国一档点了「看全国」：没拖过时镜头停在整个中国，不停在初始镜头。
    @State var isWholeNation = false
    /// 地图的可见区域。按钮在地图层外面，算镜头时用这一份。
    @State var lastVisible = CGRect.zero
    /// 标题区下沿、卡片上沿（全局坐标）。地图的可见区域夹在中间。
    @State var edges = XinghuoLayoutEdges()

    struct CameraFlight: Equatable {
        let scope: XinghuoScope
        let from: XinghuoCamera
        let start: Date
    }

    /// 「回到原位」「看全国」飞过去的时长（秒）。
    static let flightDuration = 0.45

    struct ReportedScale: Equatable {
        let zoom: Double
        let metersPerPoint: Double
    }

    /// 范围切换的时长（设计稿「切范围」约 0.7 秒；减弱动态效果时只淡入淡出）。
    static let transitionDuration = 0.7
    static let reducedTransitionDuration = 0.35
    /// 「你」在地图上的位置（屏幕比例）。偏上，让出下面的卡片。
    static let mapAnchor = CGPoint(x: 0.5, y: 0.42)
    /// 附近那一圈的半径占屏幕短边的比例。
    static let ringShare = 0.36
    /// 已授权、还没定到位时，最多等这么久再发不带坐标的请求（秒）。一次定位通常 1–2 秒。
    static let firstFixWait: TimeInterval = 3

    private var isBlind: Bool { role == .blind }
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        ZStack {
            AppColors.Flow.page.ignoresSafeArea()
            GeometryReader { proxy in
                let visible = visibleRect(proxy)
                ZStack {
                    nearbyMap(size: proxy.size)
                    // 只建正在看的那一档：切走的那张淡出后就拆掉，不留一张看不见的地图在后台按 60 帧画。
                    Group {
                        regionMap(.city, size: proxy.size, visible: visible)
                        regionMap(.nation, size: proxy.size, visible: visible)
                    }
                    .animation(.easeInOut(duration: reduceMotion ? Self.reducedTransitionDuration : Self.transitionDuration),
                               value: viewModel.scope)
                    scene(size: proxy.size, visible: visible)
                    if viewModel.scope != .nearby, viewModel.overlay(canOpenSettings: locationService.isDenied) == nil {
                        XinghuoMapGestures(onPan: { pan(by: $0, visible: visible) },
                                           onPinch: { pinch(by: $0, at: $1, visible: visible) },
                                           onTap: { tap(at: $0, visible: visible) })
                    }
                }
                .onAppear { lastVisible = visible }
                .onChange(of: visible) { lastVisible = $0 }
            }
            .ignoresSafeArea(edges: .top)
            .accessibilityHidden(true)

            // 提示块的压暗底单独一层、对读屏隐藏；提示块本身放进 `chrome`，排在标题（摘要句）后面。
            // 叠放层里读屏顺序跟绘制顺序走（记忆 `swiftui-traversal-order-follows-paint-order`），
            // 提示块单独放一层画在 `chrome` 前面时，按钮会先于摘要句被念到。
            if viewModel.overlay(canOpenSettings: locationService.isDenied) != nil {
                AppColors.Flow.page.opacity(0.9)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
            chrome
        }
        .onPreferenceChange(XinghuoLayoutEdgesKey.self) { measured in
            // 取景按第一次量到的标题和卡片算，之后锁住：点「全部 N 个区 ›」卡片变高时，没拖过的地图不跟着跳。
            if edges.cardTop == nil || measured.headerBottom == nil || measured.cardTop == nil { edges = measured }
        }
        // 字号变了标题和卡片都变：重新量。
        .onChange(of: dynamicTypeSize) { _ in edges = XinghuoLayoutEdges() }
        // 区界查完、本市的初始镜头才按全城算：查完之前拖过的那一下作废，换成新的初始镜头。
        .onChange(of: viewModel.cityExtent == nil) { isPending in
            if !isPending { movedCameras[.city] = nil }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task {
            await refreshIfNeeded()
            await viewModel.loadBoundaries(using: XinghuoBoundaryService.shared)
        }
        .onChange(of: locationService.currentLocation != nil) { hasFix in
            guard hasFix else { return }
            Task { await refreshIfNeeded() }
        }
        .onChange(of: viewModel.snapshot) { snapshot in
            if snapshot != nil, entryStart == nil { entryStart = Date() }
            // 定位后才拿到城市、或换了城市：区界跟着查。
            Task { await viewModel.loadBoundaries(using: XinghuoBoundaryService.shared) }
        }
        // 先拿到的快照没有附近（还没定位）、后来才有：光团的浮现从有附近的那一刻算，不然直接蹦出来。
        .onChange(of: viewModel.snapshot?.nearby != nil) { hasNearby in
            if hasNearby { entryStart = Date() }
        }
    }

    // MARK: - 数据

    /// 请求带的坐标：只认真实定位（GCJ-02）。拿不到就不带，后端回 `nearby` / `city` 为 `null`，页面如实说「还不知道你在哪」。
    /// 演示坐标只在 UI 测试强制演示定位时用 —— 拿北京的演示坐标去问，说的是别人那座城市有多少人。
    private var requestOrigin: CLLocationCoordinate2D? {
        guard locationService.currentLocation != nil || locationService.isDemoLocationForcedForTesting else { return nil }
        return locationService.effectiveBackendLocation
    }

    private func refreshIfNeeded() async {
        // 已授权但还没有位置：只取一次，不开持续定位（位置上报的意图不归这一页管）。
        if locationService.isAuthorized, locationService.currentLocation == nil {
            locationService.requestOneTimeLocation()
            // 已授权就先等一会儿定位，别马上发不带坐标的请求：那样附近一档会先说「还不知道你在哪」，定位到了再改口。
            // 等不到也照样发（全国不需要定位），定位后面再到时 `onChange` 会补拉一次。
            if viewModel.snapshot == nil, !locationService.isDemoLocationForcedForTesting {
                let deadline = Date().addingTimeInterval(Self.firstFixWait)
                while locationService.currentLocation == nil, Date() < deadline, !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        }
        guard !Task.isCancelled else { return }
        let origin = requestOrigin
        guard viewModel.needsLoad(origin: origin) else { return }
        await viewModel.load(using: appState.xinghuo, origin: origin)
    }

    private func reload() {
        Task { await viewModel.load(using: appState.xinghuo, origin: requestOrigin) }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url) // guard:allow raw-open-url 系统设置页，不是拨号
    }

    // MARK: - 地图（装饰，对读屏隐藏）

    private func ringPoints(_ size: CGSize) -> Double {
        Double(min(size.width, size.height)) * Self.ringShare
    }

    private func zoomLevel(radiusKm: Double, size: CGSize, latitude: Double) -> Double {
        // 取到 0.1 级：同一个半径反复算出来的值要一模一样，不然地图会被 `.id` 反复重建。
        (XinghuoNearbyProjection.zoomLevel(radiusKm: radiusKm, ringPoints: ringPoints(size), latitude: latitude) * 10).rounded() / 10
    }

    @ViewBuilder
    private func nearbyMap(size: CGSize) -> some View {
        if let origin = viewModel.origin, let nearby = viewModel.snapshot?.nearby {
            let zoom = zoomLevel(radiusKm: nearby.radiusKm, size: size, latitude: origin.latitude)
            let isShown = viewModel.scope == .nearby
            MapViewWrapper(
                centerCoordinate: origin,
                showsUserLocation: false,
                zoomLevel: CGFloat(zoom),
                showsScale: false,
                screenAnchor: Self.mapAnchor,
                tracksUserLocation: false,
                animatesCenterChanges: false,
                isDecorative: true,
                onMetersPerPoint: { record($0, zoom: zoom, for: .nearby) }
            )
            // 地图组件只在创建时设缩放：半径从 3 公里放大到 10 公里时换一张。
            .id(zoom)
            .allowsHitTesting(false)
            .opacity(isShown ? 1 : 0)
            .scaleEffect(isShown || reduceMotion ? 1 : 0.68)
            .animation(.easeInOut(duration: reduceMotion ? Self.reducedTransitionDuration : Self.transitionDuration),
                       value: viewModel.scope)
        }
    }

    /// 记下某一档地图回报的比例尺。回调在高德的代理方法里，别在那里直接改 SwiftUI 状态。
    /// 高德偶尔在布局前回报 0：不收，留着公式值。
    private func record(_ metersPerPoint: Double, zoom: Double, for scope: XinghuoScope) {
        guard metersPerPoint.isFinite, metersPerPoint > 0 else { return }
        DispatchQueue.main.async {
            let previous = reportedScales[scope]
            if previous?.zoom != zoom || abs((previous?.metersPerPoint ?? 0) - metersPerPoint) > 0.01 {
                reportedScales[scope] = ReportedScale(zoom: zoom, metersPerPoint: metersPerPoint)
            }
        }
    }

    private func projection(size: CGSize) -> XinghuoNearbyProjection? {
        guard let origin = viewModel.origin, let nearby = viewModel.snapshot?.nearby else { return nil }
        let zoom = zoomLevel(radiusKm: nearby.radiusKm, size: size, latitude: origin.latitude)
        let reported = reportedScales[.nearby]?.zoom == zoom ? reportedScales[.nearby]?.metersPerPoint : nil
        return XinghuoNearbyProjection(
            origin: origin,
            center: CGPoint(x: size.width * Self.mapAnchor.x, y: size.height * Self.mapAnchor.y),
            metersPerPoint: reported ?? XinghuoNearbyProjection.metersPerPoint(zoomLevel: zoom, latitude: origin.latitude)
        )
    }

    /// 本市 / 全国的地图：高德底图加地图自己画的色块（`XinghuoRegionMap`）。镜头由我们驱动：拖动、缩放、飞回原位时每帧对齐。
    /// 只在这一档正显示时建。全国要等中国的轮廓查到才建：没有蒙版会把别国露出来。
    @ViewBuilder
    private func regionMap(_ scope: XinghuoScope, size: CGSize, visible: CGRect) -> some View {
        if let key = regionMapKey(scope), viewModel.scope == scope, XinghuoRegionMap.isAvailable {
            let isCity = scope == .city
            let content = XinghuoRegionMap.content(
                boundaries: isCity ? viewModel.cityBoundaries : viewModel.provinceBoundaries, isCity: isCity, tiers: viewModel.tiers(scope),
                mine: isCity ? viewModel.mineDistrict?.adcode : viewModel.snapshot?.city.map { XinghuoChoropleth.provinceCode($0.adcode) },
                selected: viewModel.selected, metric: viewModel.metric, isDark: isDark)
            TimelineView(.animation(paused: flight == nil)) { timeline in
                if let request = camera(scope, visible: visible, at: timeline.date)?.projection(in: visible) {
                    XinghuoRegionMap(
                        projection: request, size: size, boundaries: content.boundaries, fills: content.fills,
                        outlines: content.outlines,
                        mask: scope == .nation ? viewModel.countryOutline : nil,
                        maskColor: UIColor(xinghuoRGB: isDark ? AppColors.Flow.pageTone.dark : AppColors.Flow.pageTone.light),
                        landColor: UIColor(xinghuoRGB: isDark ? AppColors.Xinghuo.emptyTierTone.dark : AppColors.Xinghuo.emptyTierTone.light),
                        onMetersPerPoint: { record($0, zoom: request.zoomLevel, for: scope) }
                    )
                }
            }
            // 换了城市换一张；同一座城市里镜头变了不重建。
            .id(key)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func regionMapKey(_ scope: XinghuoScope) -> String? {
        switch scope {
        case .nearby: return nil
        case .city: return viewModel.snapshot?.city?.adcode
        case .nation: return viewModel.snapshot != nil && viewModel.countryOutline != nil ? "nation" : nil
        }
    }

    /// 循环动效只在页面看得见、App 在前台时走（`FlowLoopingPulse` 同一条规矩）。
    private var isAnimating: Bool {
        guard isVisible, scenePhase == .active else { return false }
        if !reduceMotion { return true }
        // 减弱动态效果：只在淡入淡出那 0.35 秒里走时间线。
        return settledTransition < transition.start
    }

    private func scene(size: CGSize, visible: CGRect) -> some View {
        // 区和省的路径不每帧重算：只有飞回原位途中按时间重算，平时跟着镜头（拖动、缩放）和数据变。
        let still = regionInputs(visible: visible, at: Date())
        let projection = projection(size: size)
        let isAnimating = isAnimating
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating && flight == nil)) { timeline in
            Canvas { context, canvasSize in
                let now = timeline.date
                let regions = flight == nil ? still : regionInputs(visible: visible, at: now)
                XinghuoScene(
                    snapshot: viewModel.snapshot,
                    projection: projection,
                    layers: layers(at: now),
                    metric: viewModel.metric,
                    cityRegions: regions.city,
                    // 全国的地图要等中国的轮廓查到才建：没建时不写省名，不然一堆字浮在空白页上。
                    nationRegions: regionMapKey(.nation) != nil && XinghuoRegionMap.isAvailable ? regions.nation : [],
                    mineDistrict: viewModel.mineDistrict?.adcode,
                    cityMe: regions.cityMe,
                    mineProvince: viewModel.snapshot?.city.map { XinghuoChoropleth.provinceCode($0.adcode) },
                    nationMe: regions.nationMe,
                    selected: viewModel.selected,
                    mapRect: visible,
                    isDark: isDark,
                    time: now.timeIntervalSinceReferenceDate,
                    // 数据刚到、`entryStart` 还没记下的那一帧按 0 算（全不显示），不按 nil（全显示），否则光团先闪一下再浮现。
                    sinceEntry: reduceMotion ? nil : entryStart.map { now.timeIntervalSince($0) } ?? 0,
                    loops: !reduceMotion && isAnimating
                )
                .draw(in: &context, size: canvasSize)
            }
        }
    }

    /// 点区 / 省：描边加粗，排行里那一行加底色（不在前几名时顶替最后一行）。
    func select(adcode: String?) {
        guard adcode != viewModel.selected else { return }
        HapticFeedback.play(.tick)
        viewModel.select(adcode: adcode)
    }

    private func switchMetric(to metric: XinghuoMetric) {
        guard metric != viewModel.metric else { return }
        HapticFeedback.play(.tick)
        // 换一种人也按「切过来」重新依次上色。减弱动态效果时不重放：颜色直接换，时间线不动
        // （重放会走淡入分支，时间线又已停下，当前这一档会停在透明那一帧）。
        if !reduceMotion {
            let now = Date()
            transition = Transition(from: viewModel.scope, to: viewModel.scope, start: now, fromProgress: Double(viewModel.scope.rawValue))
        }
        viewModel.select(metric: metric)
        edges = XinghuoLayoutEdges()
        resetCamera()
    }

    // MARK: - 范围切换的时间线

    struct Transition: Equatable {
        let from: XinghuoScope
        let to: XinghuoScope
        let start: Date
        /// 切换那一刻的连续进度（0 附近 / 1 本市 / 2 全国）。上一次还没走完就再切，从半路接着走。
        let fromProgress: Double
    }

    private func progress(at date: Date) -> Double {
        let target = Double(transition.to.rawValue)
        let elapsed = date.timeIntervalSince(transition.start) / Self.transitionDuration
        return transition.fromProgress + (target - transition.fromProgress) * XinghuoScene.ease(elapsed)
    }

    private func layers(at date: Date) -> XinghuoScene.Layers {
        if reduceMotion {
            // 只淡入淡出：旧范围淡出、新范围淡入，不缩放、不倾斜、不升起。
            let fade = XinghuoScene.clamp(date.timeIntervalSince(transition.start) / Self.reducedTransitionDuration)
            func alpha(_ scope: XinghuoScope) -> Double {
                if scope == transition.to { return fade }
                return scope == transition.from ? 1 - fade : 0
            }
            return XinghuoScene.Layers(nearby: alpha(.nearby), city: alpha(.city), nation: alpha(.nation), nearbyCollapse: 0)
        }
        let m = progress(at: date)
        // 附近和全国直接互切时进度会经过 1（本市），但这时本市底图没有建（`cityMap`）：
        // 本市层保持不显示，不然本市的色块会在没有底图的画面上闪 0.7 秒。
        let skipsCity = transition.from != .city && transition.to != .city
        return XinghuoScene.Layers(
            nearby: XinghuoScene.clamp(1 - m),
            city: skipsCity ? 0 : XinghuoScene.clamp(1 - abs(m - 1)),
            nation: XinghuoScene.clamp(m - 1),
            nearbyCollapse: XinghuoScene.clamp(m)
        )
    }

    private func switchScope(to scope: XinghuoScope) {
        guard scope != viewModel.scope else { return }
        let now = Date()
        transition = Transition(from: viewModel.scope, to: scope, start: now, fromProgress: progress(at: now))
        viewModel.select(scope: scope)
        movedCameras = [:]
        isWholeNation = false
        flight = nil
        edges = XinghuoLayoutEdges()
        HapticFeedback.play(.tick)
        if reduceMotion {
            Task {
                try? await Task.sleep(nanoseconds: UInt64((Self.reducedTransitionDuration + 0.05) * 1_000_000_000))
                settledTransition = now
            }
        }
    }
}

// MARK: - 标题、范围按钮、卡片

extension XinghuoMapView {
    /// 标题在上、卡片贴底，中间留给地图。
    ///
    /// 卡片放进按内容定高的滚动容器（`HugContentHeight`）：默认字号下它只有内容那么高，最大字号装不下时才滚。
    /// 不用纵向 `ViewThatFits`：字号一变就换一棵子树，真机审计会把整页文字判成「改不了字号」（记忆
    /// `viewthatfits-fails-dynamic-type-audit`）。
    private var chrome: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let overlay = viewModel.overlay(canOpenSettings: locationService.isDenied) {
                // 提示块占标题下面的空当，不和标题、范围按钮叠在一起（最大字号横屏时标题区很高）。
                overlayBlock(overlay)
            } else {
                Spacer(minLength: 0)
            }
            if viewModel.scope != .nearby, hasMovedCamera || canShowWholeNation {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if canShowWholeNation {
                        XinghuoCameraButton(kind: .wholeNation, hitHeight: isBlind ? 64 : 44) {
                            HapticFeedback.play(.tick)
                            showWholeNation()
                        }
                    }
                    if hasMovedCamera {
                        XinghuoCameraButton(kind: .reset, hitHeight: isBlind ? 64 : 44) {
                            HapticFeedback.play(.tick)
                            resetCamera()
                        }
                    }
                }
            }
            if let card = viewModel.card(role: role) {
                HugContentHeight {
                    ScrollView {
                        XinghuoCardView(card: card, buttonHitHeight: isBlind ? 64 : 44)
                            // 换范围、换陪跑员 / 跑者时排行条重新伸长（和地图上色同时）。
                            .id("\(viewModel.scope.rawValue)-\(viewModel.metric.rawValue)")
                    }
                }
                .accessibilityIdentifier("xinghuoCardScroll")
                .reportsXinghuoEdge(\.cardTop, top: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    /// 标题「身边」+ 三个范围。标题这一行念的是整句摘要 —— 它是页面第一个读屏元素。
    ///
    /// ⚠️ **不要给任何文字封字号**（`.dynamicTypeSize(...)`），对读屏隐藏的也不行：真机审计照样检查，
    /// 2026-09-23 旧版加了封顶之后一排文字全被判成「用户改不了字号」。
    private var header: some View {
        // 「陪跑员 / 跑者」放在标题那一行的右边（设计稿 v3 是范围按钮右边：我们的范围按钮字更大、盲人端 64pt，同一行放不下）。
        // 最大字号时竖排。用 `AnyLayout` 不换子树（换子树审计会判「改不了字号」）。
        let titleRow = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return VStack(alignment: .leading, spacing: 10) {
            titleRow {
                Text("身边")
                    .font(.largeTitle.bold())
                    .foregroundColor(AppColors.Flow.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(viewModel.summary(role: role, canOpenSettings: locationService.isDenied))
                    .accessibilityIdentifier("xinghuoSummary")
                    // iOS 27 起叠放层不再按绘制顺序念（#384）：同时用优先级把摘要句钉在最前。
                    .accessibilitySortPriority(1)
                if let totals = metricTotals {
                    XinghuoMetricPicker(selection: viewModel.metric, volunteers: totals.volunteers, runners: totals.runners,
                                        hitHeight: isBlind ? 64 : 44, onSelect: switchMetric)
                }
            }
            XinghuoScopePicker(selection: viewModel.scope, hitHeight: isBlind ? 64 : 44, onSelect: switchScope)
        }
        .padding(.horizontal, 6)
        .reportsXinghuoEdge(\.headerBottom, top: false)
    }

    /// 两个胶囊上的总数：本市是本市的，全国是全国的。附近没有这两个胶囊；本市查不到城市时也没有。
    private var metricTotals: (volunteers: Int, runners: Int)? {
        guard let snapshot = viewModel.snapshot, viewModel.overlay(canOpenSettings: locationService.isDenied) == nil else { return nil }
        switch viewModel.scope {
        case .nearby: return nil
        case .city: return snapshot.city.map { ($0.volunteers, $0.runners) }
        case .nation: return (snapshot.nation.volunteers, snapshot.nation.runners)
        }
    }

    private func overlayBlock(_ overlay: XinghuoViewModel.Overlay) -> some View {
        VStack(spacing: 12) {
            // 标题和说明已经在摘要句里念过（标题那一行），这里只给看屏幕的人。
            VStack(spacing: 8) {
                Text(overlay.title)
                    .font(.title3.bold())
                    .foregroundColor(AppColors.Flow.primaryText)
                Text(overlay.detail)
                    .font(.body)
                    .foregroundColor(AppColors.Flow.secondaryText)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
            switch overlay.action {
            case .reload:
                PrimaryButton(XinghuoCopy.reloadButton, tone: .navy, action: reload)
                    .accessibilityIdentifier("xinghuoReloadButton")
            case .openSettings:
                PrimaryButton(XinghuoCopy.openSettingsButton, tone: .navy, action: openSystemSettings)
                    .accessibilityIdentifier("xinghuoOpenSettingsButton")
            case nil:
                EmptyView()
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
