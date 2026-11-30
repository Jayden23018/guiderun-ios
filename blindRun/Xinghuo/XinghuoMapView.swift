import CoreLocation
import SwiftUI
import UIKit

/// 星火页（设计稿 v2，负责人 2026-11-29 批准）：身边、本市、全国此刻有多少人在陪跑。两端共用一个组件，
/// 差别只在附近那一档的说法（`XinghuoCopy`）。设计稿在 `docs/ui/mockups/xinghuo-presence-20261129/`。
///
/// 三个范围：附近 = 真实高德地图上的柔光（哪一片人多）加「绳」（正在同行的一对，示意）；
/// 本市 = 高德地图上每个区一根光柱；全国 = 高德地图上每座城市一根光柱。跟随系统明暗。
///
/// 画法：三档的底图都是高德（装饰、不可拖），各自一张；图形都由 `XinghuoScene` 用 Canvas 画在上面。
/// 本市和全国加底图是负责人 2026-11-30 定的（backend#378）：全国那一档因此带国界，上线前要送审、标审图号。
/// 取舍理由见 OpenSpec `redesign-xinghuo-presence-map`。
///
/// 读屏：地图整层隐藏。第一个元素是标题那一行，念的是一句完整的摘要（`XinghuoViewModel.summary`）；
/// 之后是三个范围按钮，再之后是卡片。本市和全国的每个区 / 每座城市挂在卡片的「操作」上（`regionActions`）。
struct XinghuoMapView: View {
    let role: UserRole

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var locationService: LocationService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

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
        .task { await refreshIfNeeded() }
        .onChange(of: locationService.currentLocation != nil) { hasFix in
            guard hasFix else { return }
            Task { await refreshIfNeeded() }
        }
        .onChange(of: viewModel.snapshot) { snapshot in
            if snapshot != nil, entryStart == nil { entryStart = Date() }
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

    /// 交给地图的中心、锚点和缩放（只由数据和屏幕尺寸决定，不随地图回报变：变了地图会被 `.id` 重建）。
    private func cityRequest(_ size: CGSize) -> XinghuoMercatorProjection? {
        XinghuoPillarLayout.cityBounds(viewModel.regions(in: .city)).map { XinghuoMercatorProjection.fitting($0, in: XinghuoPillarLayout.cityRect(in: size)) }
    }

    private func nationRequest(_ size: CGSize) -> XinghuoMercatorProjection? {
        guard viewModel.snapshot != nil else { return nil }
        return XinghuoMercatorProjection.fitting(XinghuoPillarLayout.nationBounds, in: XinghuoPillarLayout.nationRect(in: size))
    }

    /// 画柱子用的投影：地图回报了比例尺就按它算（地图实际停在哪一级就按哪一级），没回报前按交给地图的缩放算。
    private func drawn(_ request: XinghuoMercatorProjection?, scope: XinghuoScope) -> XinghuoMercatorProjection? {
        guard let request else { return nil }
        guard let reported = reportedScales[scope], reported.zoom == request.zoomLevel else { return request }
        return request.with(zoomLevel: XinghuoMercatorProjection.zoomLevel(metersPerPoint: reported.metersPerPoint,
                                                                          latitude: request.center.latitude))
    }

    /// 本市 / 全国的底图。只在这一档正显示、或正从这一档切走时才建，同一时刻最多两张高德地图（加附近那张）。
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
            // 地图组件只在创建时设缩放：数据换了城市、缩放变了时换一张。
            .id(projection.zoomLevel)
            .allowsHitTesting(false)
            .opacity(isShown ? 1 : 0)
            .animation(.easeInOut(duration: reduceMotion ? Self.reducedTransitionDuration : Self.transitionDuration),
                       value: viewModel.scope)
        }
    }

    /// 柱子立在平铺的底图上，不再倾斜（倾斜后柱脚就离开了地图上的坐标）。
    private func pillars(_ scope: XinghuoScope, request: XinghuoMercatorProjection?, size: CGSize) -> [XinghuoPillar] {
        guard let projection = drawn(request, scope: scope) else { return [] }
        return XinghuoPillarLayout.pillars(viewModel.regions(in: scope), projection: projection,
                                           maxHeight: XinghuoPillarLayout.maxHeight(scope, in: size))
    }

    /// 循环动效只在页面看得见、App 在前台时走（`FlowLoopingPulse` 同一条规矩）。
    private var isAnimating: Bool {
        guard isVisible, scenePhase == .active else { return false }
        if !reduceMotion { return true }
        // 减弱动态效果：只在淡入淡出那 0.35 秒里走时间线。
        return settledTransition < transition.start
    }

    private func scene(size: CGSize) -> some View {
        let city = pillars(.city, request: cityRequest(size), size: size)
        let nation = pillars(.nation, request: nationRequest(size), size: size)
        let projection = projection(size: size)
        let mine = nation.first { $0.region.adcode == viewModel.snapshot?.city?.adcode }
        let rect = XinghuoPillarLayout.nationRect(in: size)
        let isAnimating = isAnimating
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating)) { timeline in
            Canvas { context, canvasSize in
                let now = timeline.date
                XinghuoScene(
                    snapshot: viewModel.snapshot,
                    projection: projection,
                    layers: layers(at: now),
                    cityPillars: city,
                    nationPillars: nation,
                    nationFocus: mine?.base ?? CGPoint(x: rect.midX, y: rect.midY),
                    selected: viewModel.selected,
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
            tapPillar(at: value.location, pillars: viewModel.scope == .city ? city : nation)
        }, including: viewModel.scope == .nearby ? .none : .all)
    }

    /// 点一根柱子：卡片换成这个区 / 这座城的数字，柱子变藏青。点空白处回到全市 / 全国。
    private func tapPillar(at location: CGPoint, pillars: [XinghuoPillar]) {
        var hit: XinghuoPillar?
        var best = CGFloat.greatestFiniteMagnitude
        for pillar in pillars {
            let dx = location.x - pillar.base.x
            let dy = location.y - (pillar.base.y - pillar.height / 2)
            let distance = (dx * dx + dy * dy).squareRoot()
            // 命中范围：柱身一半高再加 10pt，至少 22pt（矮柱和只剩底座的区也点得中）。
            if distance < max(22, pillar.height / 2 + 10), distance < best {
                best = distance
                hit = pillar
            }
        }
        select(region: hit?.region)
    }

    /// 点柱子和读屏卡片上的「操作」都走这里，两条路径做的事一样。
    private func select(region: XinghuoSnapshot.Region?) {
        guard region != viewModel.selected else { return }
        HapticFeedback.play(.tick)
        viewModel.select(region: region)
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
                                       nearbyCollapse: 0, cityGrow: 1, nationGrow: 1)
        }
        let m = progress(at: date)
        let cityAlpha = XinghuoScene.clamp(1 - abs(m - 1))
        let nationAlpha = XinghuoScene.clamp(m - 1)
        return XinghuoScene.Layers(
            nearby: XinghuoScene.clamp(1 - m),
            city: cityAlpha,
            nation: nationAlpha,
            nearbyCollapse: XinghuoScene.clamp(m),
            cityGrow: cityAlpha,
            nationGrow: nationAlpha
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

    // MARK: - 标题、范围按钮、卡片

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
                        XinghuoCardView(card: card)
                            .accessibilityHint(XinghuoCopy.regionActionsHint(viewModel.scope) ?? "")
                            .accessibilityActions { regionActions }
                    }
                }
                .accessibilityIdentifier("xinghuoCardScroll")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    /// 读屏用户点不到柱子（地图整层隐藏）：本市和全国范围里，每个区 / 每座城市是卡片上的一项「操作」，
    /// 上下轻扫逐项听名字和人数，轻点两下等同点那根柱子。顺序就是后端给的顺序（按人数从多到少）。
    ///
    /// 用 `accessibilityActions` 挂在已有的卡片上，不另加只给读屏的元素：看得见的版面不变，摘要句仍是第一个元素，
    /// 附近范围列表为空时卡片上什么也不多。不用可调整（`accessibilityAdjustableAction`）：那个修饰符一挂就带
    /// 「可调整」特征，附近范围没有柱子也会这么念；条件挂上去又要换一棵子树，卡片上的滚动数字会从 0 重滚。
    @ViewBuilder
    private var regionActions: some View {
        let regions = viewModel.regions(in: viewModel.scope)
        ForEach(Array(regions.enumerated()), id: \.offset) { _, region in
            Button(XinghuoCopy.regionAction(region)) { select(region: region) }
        }
        if viewModel.selected != nil {
            Button(XinghuoCopy.backToWholeAction(viewModel.scope)) { select(region: nil) }
        }
    }

    /// 标题「身边」+ 三个范围。标题这一行念的是整句摘要 —— 它是页面第一个读屏元素。
    ///
    /// ⚠️ **不要给任何文字封字号**（`.dynamicTypeSize(...)`），对读屏隐藏的也不行：真机审计照样检查，
    /// 2026-09-23 旧版加了封顶之后一排文字全被判成「用户改不了字号」。
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("身边")
                .font(.largeTitle.bold())
                .foregroundColor(AppColors.Flow.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(viewModel.summary(role: role, canOpenSettings: locationService.isDenied))
                .accessibilityIdentifier("xinghuoSummary")
                // iOS 27 起叠放层不再按绘制顺序念（#384）：同时用优先级把摘要句钉在最前。
                .accessibilitySortPriority(1)
            XinghuoScopePicker(selection: viewModel.scope, hitHeight: isBlind ? 64 : 44, onSelect: switchScope)
        }
        .padding(.horizontal, 6)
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
