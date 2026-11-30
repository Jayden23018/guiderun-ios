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
/// 画法：三档的底图都是高德（装饰、不可拖），各自一张；图形都由 `XinghuoScene` 用 Canvas 画在上面。
/// 本市和全国加底图是负责人 2026-11-30 定的（backend#378）：全国那一档因此带国界，上线前要送审、标审图号。
/// 取舍理由见 OpenSpec `redesign-xinghuo-presence-map`。
///
/// 读屏：地图整层隐藏。第一个元素是标题那一行，念的是一句完整的摘要（`XinghuoViewModel.summary`）；
/// 之后是陪跑员 / 跑者两个胶囊（本市、全国才有）、三个范围按钮，再之后是卡片；本市和全国的排行每一行是一个元素，可以逐个听。
struct XinghuoMapView: View {
    let role: UserRole

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var locationService: LocationService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @StateObject private var viewModel = XinghuoViewModel()
    @State private var isVisible = false
    @State private var transition = Transition(from: .nearby, to: .nearby, start: .distantPast, fromProgress: 0)
    /// 减弱动态效果时，过渡结束后要让时间线停下：这个值一变，视图重算、`isAnimating` 读到 false。
    @State private var settledTransition = Date.distantPast
    @State private var entryStart: Date?
    /// 高德回报的「每点多少米」，每档一张地图各记各的，按缩放级别记：换了缩放（3 公里 ↔ 10 公里）旧值就不能用。
    @State private var reportedScales: [XinghuoScope: ReportedScale] = [:]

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
                ZStack {
                    nearbyMap(size: proxy.size)
                    regionMap(.city, projection: cityRequest(proxy.size), size: proxy.size)
                    regionMap(.nation, projection: nationRequest(proxy.size), size: proxy.size)
                    scene(size: proxy.size)
                }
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

    /// 交给地图的中心、锚点和缩放（只由数据、区界和屏幕尺寸决定，不随地图回报变：变了地图会被 `.id` 重建）。
    private func cityRequest(_ size: CGSize) -> XinghuoMercatorProjection? {
        // 区界查齐了才按区界取景：一个个到的时候外接框在变，按它取景底图会被 `.id` 重建十来次。
        XinghuoRegionLayout.cityBounds(boundaries: viewModel.cityBoundariesComplete ? viewModel.cityBoundaries : [],
                                       districts: viewModel.snapshot?.city?.districts ?? [])
            .map { XinghuoMercatorProjection.fitting($0, in: XinghuoRegionLayout.mapRect(in: size)) }
    }

    private func nationRequest(_ size: CGSize) -> XinghuoMercatorProjection? {
        guard viewModel.snapshot != nil else { return nil }
        return XinghuoMercatorProjection.fitting(XinghuoRegionLayout.nationBounds, in: XinghuoRegionLayout.mapRect(in: size))
    }

    /// 画色块用的投影：地图回报了比例尺就按它算（地图实际停在哪一级就按哪一级），没回报前按交给地图的缩放算。
    private func drawn(_ request: XinghuoMercatorProjection?, scope: XinghuoScope) -> XinghuoMercatorProjection? {
        guard let request else { return nil }
        guard let reported = reportedScales[scope], reported.zoom == request.zoomLevel else { return request }
        return request.with(zoomLevel: XinghuoMercatorProjection.zoomLevel(metersPerPoint: reported.metersPerPoint,
                                                                          latitude: request.center.latitude))
    }

    /// 本市 / 全国的底图。只在这一档正显示、或正从这一档切走时才建，`from` 要到下一次切换才变，所以切走的那张会留到那时：加上附近那张，最多同时三张高德地图。
    @ViewBuilder
    private func regionMap(_ scope: XinghuoScope, projection: XinghuoMercatorProjection?, size: CGSize) -> some View {
        if let projection, viewModel.scope == scope || transition.from == scope {
            let isShown = viewModel.scope == scope
            MapViewWrapper(
                centerCoordinate: projection.center,
                showsUserLocation: false,
                zoomLevel: CGFloat(projection.zoomLevel),
                showsScale: false,
                screenAnchor: CGPoint(x: projection.anchor.x / max(size.width, 1), y: projection.anchor.y / max(size.height, 1)),
                tracksUserLocation: false,
                animatesCenterChanges: false,
                isDecorative: true,
                onMetersPerPoint: { record($0, zoom: projection.zoomLevel, for: scope) }
            )
            // 地图组件只在创建时设缩放：换了城市、区界查到后取景变了，换一张。
            .id("\(projection.zoomLevel)|\(projection.center.latitude)|\(projection.center.longitude)")
            .allowsHitTesting(false)
            .opacity(isShown ? 1 : 0)
            .animation(.easeInOut(duration: reduceMotion ? Self.reducedTransitionDuration : Self.transitionDuration),
                       value: viewModel.scope)
        }
    }

    /// 本市各区：区界投到屏幕上，按当前这种人分档。上色先后按人数从多到少。
    private func cityRegions(_ projection: XinghuoMercatorProjection?) -> [XinghuoScene.Region] {
        guard let projection, let city = viewModel.snapshot?.city else { return [] }
        var totals = Dictionary(XinghuoChoropleth.districts(city).map { ($0.adcode, $0) }, uniquingKeysWith: { first, _ in first })
        // 不设区的城市整块是一个边界，编码就是城市自己的：按全市的数上色。
        if totals[city.adcode] == nil {
            totals[city.adcode] = XinghuoAreaTotal(adcode: city.adcode, name: city.name, volunteers: city.volunteers, runners: city.runners)
        }
        return XinghuoScene.regions(viewModel.cityBoundaries, code: { $0.adcode }, totals: totals, metric: viewModel.metric,
                                    projection: projection) { region, _ in Double(region.count) }
    }

    /// 全国各省：同省城市相加后分档。上色先后按离你所在城市多远（从你所在的省向外）；不知道你在哪时按人数。
    private func nationRegions(_ projection: XinghuoMercatorProjection?, me: CGPoint?) -> [XinghuoScene.Region] {
        guard let projection, let snapshot = viewModel.snapshot else { return [] }
        let totals = Dictionary(XinghuoChoropleth.provinces(snapshot.nation.cities).map { ($0.adcode, $0) },
                                uniquingKeysWith: { first, _ in first })
        return XinghuoScene.regions(viewModel.provinceBoundaries, code: { XinghuoChoropleth.provinceCode($0.adcode) }, totals: totals,
                                    metric: viewModel.metric, projection: projection) { region, label in
            guard let me else { return Double(region.count) }
            return -Double(hypot(label.x - me.x, label.y - me.y))
        }
    }

    /// 循环动效只在页面看得见、App 在前台时走（`FlowLoopingPulse` 同一条规矩）。
    private var isAnimating: Bool {
        guard isVisible, scenePhase == .active else { return false }
        if !reduceMotion { return true }
        // 减弱动态效果：只在淡入淡出那 0.35 秒里走时间线。
        return settledTransition < transition.start
    }

    private func scene(size: CGSize) -> some View {
        let cityProjection = drawn(cityRequest(size), scope: .city)
        let nationProjection = drawn(nationRequest(size), scope: .nation)
        let city = cityRegions(cityProjection)
        let myCity = viewModel.snapshot.flatMap { snapshot in snapshot.city.flatMap { mine in snapshot.nation.cities.first { $0.adcode == mine.adcode } } }
        // 你所在的城市不在 `nation.cities` 里（那里还没有人，或后端还没查到代表点）时，点落在请求坐标上。
        let nationMe = nationProjection.flatMap { projection -> (point: CGPoint, city: String)? in
            guard let city = viewModel.snapshot?.city else { return nil }
            if let myCity { return (projection.point(for: CLLocationCoordinate2D(latitude: myCity.lat, longitude: myCity.lng)), city.name) }
            return viewModel.origin.map { (projection.point(for: $0), city.name) }
        }
        let nation = nationRegions(nationProjection, me: nationMe?.point)
        let cityMe = viewModel.origin.flatMap { origin in cityProjection.map { $0.point(for: origin) } }
        let projection = projection(size: size)
        let isAnimating = isAnimating
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating)) { timeline in
            Canvas { context, canvasSize in
                let now = timeline.date
                XinghuoScene(
                    snapshot: viewModel.snapshot,
                    projection: projection,
                    layers: layers(at: now),
                    metric: viewModel.metric,
                    cityRegions: city,
                    nationRegions: nation,
                    mineDistrict: viewModel.mineDistrict?.adcode,
                    cityMe: cityMe,
                    mineProvince: viewModel.snapshot?.city.map { XinghuoChoropleth.provinceCode($0.adcode) },
                    nationMe: nationMe,
                    selected: viewModel.selected,
                    mapRect: XinghuoRegionLayout.mapRect(in: canvasSize),
                    isDark: isDark,
                    time: now.timeIntervalSinceReferenceDate,
                    // 数据刚到、`entryStart` 还没记下的那一帧按 0 算（全不显示），不按 nil（全显示），否则光团先闪一下再浮现。
                    sinceEntry: reduceMotion ? nil : entryStart.map { now.timeIntervalSince($0) } ?? 0,
                    loops: !reduceMotion && isAnimating
                )
                .draw(in: &context, size: canvasSize)
            }
        }
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { value in
            let regions = viewModel.scope == .city ? city : nation
            // 点中哪个区 / 省就选它，点在区外（海上、外省）回到全市 / 全国。
            select(adcode: regions.first { $0.path.contains(value.location, eoFill: true) }?.code)
        }, including: viewModel.scope == .nearby ? .none : .all)
    }

    /// 点区 / 省：描边加粗，排行里那一行加底色（不在前几名时顶替最后一行）。
    private func select(adcode: String?) {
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
            return XinghuoScene.Layers(nearby: alpha(.nearby), city: alpha(.city), nation: alpha(.nation),
                                       nearbyCollapse: 0, cityFill: 1, nationFill: 1)
        }
        let m = progress(at: date)
        // 附近和全国直接互切时进度会经过 1（本市），但这时本市底图没有建（`regionMap`）：
        // 本市层保持不显示，不然本市的色块会在没有底图的画面上闪 0.7 秒。
        let skipsCity = transition.from != .city && transition.to != .city
        // 依次上色：切到这一档（或在这一档换了陪跑员 / 跑者）那一刻从头来，约 0.7 秒；切走时保持上满。
        let fill = XinghuoScene.clamp(date.timeIntervalSince(transition.start) / Self.transitionDuration)
        return XinghuoScene.Layers(
            nearby: XinghuoScene.clamp(1 - m),
            city: skipsCity ? 0 : XinghuoScene.clamp(1 - abs(m - 1)),
            nation: XinghuoScene.clamp(m - 1),
            nearbyCollapse: XinghuoScene.clamp(m),
            cityFill: transition.to == .city ? fill : 1,
            nationFill: transition.to == .nation ? fill : 1
        )
    }

    private func switchScope(to scope: XinghuoScope) {
        guard scope != viewModel.scope else { return }
        let now = Date()
        transition = Transition(from: viewModel.scope, to: scope, start: now, fromProgress: progress(at: now))
        viewModel.select(scope: scope)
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
            if let card = viewModel.card(role: role) {
                HugContentHeight {
                    ScrollView {
                        XinghuoCardView(card: card, buttonHitHeight: isBlind ? 64 : 44)
                            // 换范围、换陪跑员 / 跑者时排行条重新伸长（和地图上色同时）。
                            .id("\(viewModel.scope.rawValue)-\(viewModel.metric.rawValue)")
                    }
                }
                .accessibilityIdentifier("xinghuoCardScroll")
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
