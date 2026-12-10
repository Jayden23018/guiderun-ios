import CoreLocation
import MAMapKit
import SwiftUI
import UIKit

// MARK: - Map Annotation Item

/// 地图标注数据模型
enum MapAnnotationKind: Equatable, Sendable {
    case orderStart
    case currentLocation
    case peer
    case generic
    /// 历史轨迹的两端。与 `orderStart` 分开：那个标的是订单**约定**的出发地，
    /// 这两个标的是实际**跑出来**的第一个和最后一个轨迹点，两者可以差出几百米。
    case routeStart
    case routeEnd
    /// 跑后详情（阶段 4）的自绘标注，图形在 `RunRouteGlyph`。文字就是画在图上的那几个字。
    case runKilometre(Int)
    case runRest(String)
    case runBubble(String)
    case runEndpoint(isStart: Bool, compact: Bool) // 跑步记录（#823）起点绿、终点红圆点；`compact` = 列表 88pt 小图
}

struct MapAnnotationItem: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let subtitle: String?
    var kind: MapAnnotationKind = .orderStart
}

struct MapPolylineItem: Identifiable {
    let id: String
    let coordinates: [CLLocationCoordinate2D]
    var isPrimary = false
    /// 跑后详情的路线分层；nil 走上面两个旧开关。
    var routeStyle: RouteLineStyle?

    /// 判「这条线变没变」的键。直接比原始经纬度，不再逐点格式化成字符串：
    /// 地图每次刷新都要对每条线算两遍，跑完一小时约 700 个点，格式化全在主线程上。
    var signature: MapPolylineSignature {
        MapPolylineSignature(
            latitudes: coordinates.map(\.latitude),
            longitudes: coordinates.map(\.longitude),
            routeStyle: routeStyle
        )
    }
}

struct MapPolylineSignature: Equatable {
    let latitudes: [Double]
    let longitudes: [Double]
    let routeStyle: RouteLineStyle?
}

/// 跑后详情的三层路线（`docs/research/amap-gradient-polyline-and-outline-20260924.md`）。
/// 高德折线**没有描边属性**，描边就是垫在下面的一条更宽的线。
enum RouteLineStyle: Equatable {
    /// 近黑 `#1C1C1E`，亮暗同值：D8 三档配速色压它都 ≥ 3.81:1，压白色的「中」「慢」只有 2.61 / 1.88（负责人 2026-09-24 拍板）。
    case outline
    /// `indexes` 即 `MAMultiPolyline.drawStyleIndexes`；`fractions` 比它多一个，0 = 快、1 = 慢。
    case pace(indexes: [Int], fractions: [Double])
    /// 点分段行时那一公里底下的一条宽黄带，夹在描边和配速线之间。
    case highlight
}

// MARK: - AMap Container

/// 高德地图 UIViewRepresentable 桥接组件。
/// 将 MAMapView 嵌入 SwiftUI 视图层级，支持用户位置、标注和缩放控制。
struct AMapContainer: UIViewRepresentable {

    let centerCoordinate: CLLocationCoordinate2D
    var showsUserLocation: Bool = true
    var annotations: [MapAnnotationItem] = []
    var polylines: [MapPolylineItem] = []
    var zoomLevel: CGFloat = 15.0
    var recenterToken: Int = 0
    var showsCompass: Bool = false
    /// 比例尺。星火页传 false：那一页自己画了「3 公里」的圈，比例尺是重复的噪音。
    var showsScale: Bool = true
    var screenAnchor: CGPoint = CGPoint(x: 0.5, y: 0.5)
    var tracksUserLocation: Bool = true
    var animatesCenterChanges: Bool = true
    /// 主路线适配视野时四周留的边。跑后详情用它把路线挤到底部卡片上方。
    var fitEdgePadding = UIEdgeInsets(top: 32, left: 24, bottom: 32, right: 24)
    var mutedBasemap: Bool = false // 跑步记录的低饱和底图与重新取景（#823），见 `AMapContainer+RunRecord.swift`
    /// 每次缩放停下时回报「每点多少米」。星火页在地图上面叠一层自己画的图形，靠它对齐（只有星火页传）。
    var onMetersPerPoint: ((Double) -> Void)?
    /// 自己的蓝点带朝向、对方的点平滑移动（#1111）。只有跑步四屏打开，见 `MapLiveMotion.swift`。
    var showsLiveMotion: Bool = false

    func makeUIView(context: Context) -> AMapHostView {
        let mapView = MAMapView(frame: .zero)
        mapView.delegate = context.coordinator
        context.coordinator.showsLiveMotion = showsLiveMotion
        mapView.showsUserLocation = showsUserLocation
        mapView.userTrackingMode = desiredUserTrackingMode
        mapView.setZoomLevel(zoomLevel, animated: false)
        mapView.screenAnchor = screenAnchor
        mapView.setCenter(centerCoordinate, animated: false)
        mapView.showsCompass = showsCompass
        mapView.showsScale = showsScale
        // 跟随系统明暗（design-direction §2 的裁决），全 App 的地图都走这里。
        context.coordinator.routeContrast = RunPaceContrast(environment: context.environment)
        mapView.mapType = Self.mapType(isDark: context.coordinator.isDark)
        context.coordinator.onMetersPerPoint = onMetersPerPoint
        // AidRun updates peer/order markers at multi-second cadence and does not
        // perform in-app turn-by-turn navigation. A 10 fps ceiling is sufficient
        // for panning while preventing an idle home map from driving the main
        // run loop at 60 fps. Default mode also yields rendering while a parent
        // ScrollView is actively tracking a vertical gesture.
        mapView.maxRenderFrame = 10
        mapView.isAllowDecreaseFrame = true
        mapView.runLoopMode = .default
        // MAMapView changes its accessibility tree while it renders. SwiftUI supplies one stable summary element instead.
        mapView.isAccessibilityElement = false
        mapView.accessibilityElementsHidden = true
        let hostView = AMapHostView(mapView: mapView)
        if mutedBasemap { configureRunRecordMap(hostView, coordinator: context.coordinator) }
        context.coordinator.headingIndicator.setActive(showsLiveMotion && showsUserLocation, on: mapView)
        return hostView
    }

    func updateUIView(_ hostView: AMapHostView, context: Context) {
        let mapView = hostView.mapView
        context.coordinator.showsLiveMotion = showsLiveMotion
        context.coordinator.reduceMotion = context.environment.accessibilityReduceMotion
        context.coordinator.headingIndicator.setActive(showsLiveMotion && showsUserLocation, on: mapView)
        // 更新用户位置显示
        if mapView.showsUserLocation != showsUserLocation {
            mapView.showsUserLocation = showsUserLocation
        }
        if mapView.userTrackingMode != desiredUserTrackingMode {
            mapView.userTrackingMode = desiredUserTrackingMode
        }

        if mapView.showsCompass != showsCompass { mapView.showsCompass = showsCompass }

        let routeContrast = RunPaceContrast(environment: context.environment)
        if context.coordinator.routeContrast != routeContrast {
            context.coordinator.routeContrast = routeContrast
            mapView.mapType = Self.mapType(isDark: routeContrast.isDark)
            // 跑后路线的配速色亮暗不同值、描边随「增强对比度」变宽：三层一起删，由下面的 syncPolylines 按数组顺序、按新配色加回，
            // 叠放顺序才不会乱。降饱和那层也删掉重加（实现在 `AMapContainer+RunRecord.swift`）。
            context.coordinator.resetRunRecordStyling(on: mapView)
        }

        context.coordinator.onMetersPerPoint = onMetersPerPoint

        let screenAnchorDidChange =
            abs(context.coordinator.lastScreenAnchor.x - screenAnchor.x) > 0.001 ||
            abs(context.coordinator.lastScreenAnchor.y - screenAnchor.y) > 0.001
        if screenAnchorDidChange {
            mapView.screenAnchor = screenAnchor
            context.coordinator.lastScreenAnchor = screenAnchor
        }

        // 更新地图中心（仅在坐标变化超过阈值时移动，避免频繁跳动）。
        // recenterToken 变化时强制回到传入坐标，用于“回到当前位置”。
        let currentCenter = mapView.centerCoordinate
        let threshold: Double = 0.0001
        let drifted =
            abs(currentCenter.latitude - centerCoordinate.latitude) > threshold ||
            abs(currentCenter.longitude - centerCoordinate.longitude) > threshold
        if context.coordinator.lastRecenterToken != recenterToken ||
           screenAnchorDidChange ||
           drifted {
            mapView.setCenter(centerCoordinate, animated: animatesCenterChanges)
            context.coordinator.lastRecenterToken = recenterToken
        }

        // 同步标注
        if syncAnnotations(on: mapView, coordinator: context.coordinator) {
            ClientFlowDiagnostics.record(event: "applied", operation: "map-annotations")
        }
        syncPolylines(on: mapView, coordinator: context.coordinator)
        refitPrimaryIfPaddingChanged(on: mapView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ hostView: AMapHostView, coordinator: Coordinator) {
        hostView.mapView.delegate = nil
        coordinator.headingIndicator.setActive(false, on: hostView.mapView)
        hostView.mapView.showsUserLocation = false
        coordinator.styledAnnotationsByID.removeAll()
        for entry in coordinator.polylinesByID.values {
            coordinator.remove(entry, from: hostView.mapView)
        }
        coordinator.polylinesByID.removeAll()
        coordinator.lastFittedPrimarySignature = nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Private

    private var desiredUserTrackingMode: MAUserTrackingMode {
        showsUserLocation && tracksUserLocation ? .follow : .none
    }

    static func mapType(isDark: Bool) -> MAMapType {
        isDark ? .standardNight : .standard
    }

    private func syncAnnotations(on mapView: MAMapView, coordinator: Coordinator) -> Bool {
        var didChange = false
        let incomingIDs = Set(annotations.map(\.id))
        let removedIDs = coordinator.styledAnnotationsByID.keys.filter { !incomingIDs.contains($0) }
        for id in removedIDs {
            if let annotation = coordinator.styledAnnotationsByID.removeValue(forKey: id) {
                mapView.removeAnnotation(annotation)
                didChange = true
            }
        }

        for item in annotations {
            if let existing = coordinator.styledAnnotationsByID[item.id] {
                didChange = existing.update(with: item, animatesPeer: coordinator.showsLiveMotion, reduceMotion: coordinator.reduceMotion) || didChange
            } else {
                let annotation = StyledMapPointAnnotation(item: item)
                coordinator.styledAnnotationsByID[item.id] = annotation
                mapView.addAnnotation(annotation)
                didChange = true
            }
        }
        return didChange
    }

    private func syncPolylines(on mapView: MAMapView, coordinator: Coordinator) {
        let drawablePolylines = polylines.filter { $0.coordinates.count >= 2 }
        let incomingIDs = Set(drawablePolylines.map(\.id))
        for id in coordinator.polylinesByID.keys.filter({ !incomingIDs.contains($0) }) {
            if let removed = coordinator.polylinesByID.removeValue(forKey: id) {
                coordinator.remove(removed, from: mapView)
                if removed.isPrimary {
                    coordinator.lastFittedPrimarySignature = nil
                }
            }
        }

        for item in drawablePolylines {
            if coordinator.polylinesByID[item.id]?.signature == item.signature { continue }
            if updatePolylineInPlace(item, on: mapView, coordinator: coordinator) { continue }
            if let previous = coordinator.polylinesByID.removeValue(forKey: item.id) {
                coordinator.remove(previous, from: mapView)
            }
            var coordinates = item.coordinates
            let built: MAPolyline?
            if case .pace(let indexes, _) = item.routeStyle {
                built = MAMultiPolyline(
                    coordinates: &coordinates,
                    count: UInt(coordinates.count),
                    drawStyleIndexes: indexes.map { NSNumber(value: $0) }
                )
            } else {
                built = MAPolyline(coordinates: &coordinates, count: UInt(coordinates.count))
            }
            guard let overlay = built else { continue }
            let entry = PolylineEntry(
                overlay: overlay,
                coordinates: item.coordinates,
                signature: item.signature,
                isPrimary: item.isPrimary,
                routeStyle: item.routeStyle
            )
            coordinator.polylinesByID[item.id] = entry
            // 高亮带是点分段行时才加的，那时配速线早已在图上 —— 直接 add 会盖住它。
            if item.routeStyle == .highlight,
               let pace = coordinator.polylinesByID.values.first(where: { $0.routeStyle?.isPace == true })?.overlay {
                mapView.insert(overlay, below: pace)
            } else {
                mapView.add(overlay)
            }
            if item.isPrimary, coordinator.lastFittedPrimarySignature != item.signature {
                fitPrimary(overlay, signature: item.signature, on: mapView, coordinator: coordinator)
            }
        }
    }

    /// 继承 `MAAnimatedAnnotation`（它本身是 `MAPointAnnotation`）：对方的点要能平滑移动（#1111），其余标注照旧直接设坐标。
    /// 跑步中的已跑路线每轮多几个点（#1111）：在同一条线上换点，不删了重加 —— 省掉重建图层，主要为省电。
    /// 只限跑步四屏的普通线；配速分段线、要自动取景的主路线仍走 `syncPolylines` 的重建。返回 false = 没换成，照旧重建。
    private func updatePolylineInPlace(_ item: MapPolylineItem, on mapView: MAMapView, coordinator: Coordinator) -> Bool {
        guard coordinator.showsLiveMotion, item.routeStyle == nil, !item.isPrimary,
              let existing = coordinator.polylinesByID[item.id], existing.routeStyle == nil, !existing.isPrimary else { return false }
        var coordinates = item.coordinates
        guard existing.overlay.setPolylineWithCoordinates(&coordinates, count: coordinates.count) else { return false }
        // 头文件 `MAOverlayRenderer.h`：关联的 overlay 更新后调这个刷新，否则线可能不变长。
        mapView.renderer(for: existing.overlay)?.setNeedsUpdate()
        coordinator.polylinesByID[item.id] = PolylineEntry(
            overlay: existing.overlay,
            coordinates: item.coordinates,
            signature: item.signature,
            isPrimary: false
        )
        return true
    }

    final class StyledMapPointAnnotation: MAAnimatedAnnotation {
        let id: String
        var kind: MapAnnotationKind
        /// 最后一次传进来的坐标。动画途中 `coordinate` 是插值出来的中间点，判「变没变」要比它，
        /// 否则每次 SwiftUI 重算（拖抽屉时一秒几十次）都会对同一个点再加一段动画。
        private var target: CLLocationCoordinate2D
        private var targetSetAt = Date()

        init(item: MapAnnotationItem) {
            self.id = item.id
            self.kind = item.kind
            self.target = item.coordinate
            super.init()
            coordinate = item.coordinate
            title = item.title
            subtitle = item.subtitle
        }

        @discardableResult
        func update(with item: MapAnnotationItem, animatesPeer: Bool = false, reduceMotion: Bool = false) -> Bool {
            let moved =
                abs(target.latitude - item.coordinate.latitude) > 0.0000001 ||
                abs(target.longitude - item.coordinate.longitude) > 0.0000001
            let changed = moved || kind != item.kind || title != item.title || subtitle != item.subtitle
            guard changed else { return false }
            if moved {
                let now = Date()
                let motion = PeerMarkerMotion.decide(
                    from: target,
                    to: item.coordinate,
                    sinceLastPoint: now.timeIntervalSince(targetSetAt),
                    reduceMotion: reduceMotion
                )
                // 上一段没走完就跳到终点再接新的一段：不叠队列，对方的点永远不落后超过一段。
                for animation in allMoveAnimations() ?? [] { animation.cancel() }
                coordinate = target
                if animatesPeer, item.kind == .peer, kind == .peer, case .animate(let duration) = motion {
                    var path = [item.coordinate]
                    addMoveAnimation(withKeyCoordinates: &path, count: 1, withDuration: duration, withName: nil, completeCallback: nil)
                } else {
                    coordinate = item.coordinate
                }
                target = item.coordinate
                targetSetAt = now
            }
            kind = item.kind
            title = item.title
            subtitle = item.subtitle
            return true
        }
    }

    // MARK: - Coordinator

    /// 一条线在地图上的全部东西。
    final class PolylineEntry {
        let overlay: MAPolyline
        let coordinates: [CLLocationCoordinate2D]
        let signature: MapPolylineSignature
        let isPrimary: Bool
        let routeStyle: RouteLineStyle?

        init(
            overlay: MAPolyline,
            coordinates: [CLLocationCoordinate2D],
            signature: MapPolylineSignature,
            isPrimary: Bool,
            routeStyle: RouteLineStyle? = nil
        ) {
            self.overlay = overlay
            self.coordinates = coordinates
            self.signature = signature
            self.isPrimary = isPrimary
            self.routeStyle = routeStyle
        }
    }

    final class Coordinator: NSObject, MAMapViewDelegate {
        var lastRecenterToken = 0
        var lastScreenAnchor = CGPoint(x: 0.5, y: 0.5)
        var styledAnnotationsByID: [String: StyledMapPointAnnotation] = [:]
        var polylinesByID: [String: PolylineEntry] = [:]
        var lastFittedPrimarySignature: MapPolylineSignature?
        var routeContrast = RunPaceContrast() // 明暗 + 「增强对比度」：跑后路线的配色与描边宽度都取自它（#579）
        var isDark: Bool { routeContrast.isDark }
        var onMetersPerPoint: ((Double) -> Void)?
        var showsLiveMotion = false
        var reduceMotion = false
        let headingIndicator = UserHeadingIndicator()
        var mutedWash: MAPolygon?; var lastFittedPadding: UIEdgeInsets?; var lastFittedSize = CGSize.zero // 跑步记录（#823），见 `AMapContainer+RunRecord.swift`

        func remove(_ entry: PolylineEntry, from mapView: MAMapView) {
            mapView.remove(entry.overlay)
        }

        func mapView(_ mapView: MAMapView!, didUpdate userLocation: MAUserLocation!, updatingLocation: Bool) {
            // 移动方向和速度从高德自己的定位里取（`location.course` / `speed`）；罗盘由 `headingIndicator` 自己拿。
            guard showsLiveMotion, updatingLocation else { return }
            headingIndicator.updateLocation(userLocation.location)
        }

        func mapView(_ mapView: MAMapView!, regionDidChangeAnimated animated: Bool) {
            onMetersPerPoint?(mapView.metersPerPointForCurrentZoom)
        }

        func mapView(_ mapView: MAMapView!, viewFor annotation: MAAnnotation!) -> MAAnnotationView! {
            // 用户位置使用默认蓝点
            if annotation is MAUserLocation {
                // 跑步四屏换成带朝向的蓝点（#1111），别的地图仍是高德默认蓝点。
                return showsLiveMotion ? headingIndicator.annotationView(for: annotation, on: mapView) : nil
            }
            let kind = (annotation as? StyledMapPointAnnotation)?.kind ?? .generic
            if let glyph = RunRouteGlyph.image(for: kind) {
                let reuseID = "RunRoute-\(kind)"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID)
                    ?? MAAnnotationView(annotation: annotation, reuseIdentifier: reuseID)
                view?.annotation = annotation
                view?.image = glyph.image
                view?.zIndex = glyph.zIndex
                view?.canShowCallout = false
                return view
            }
            let reuseID = "OrderPin-\(kind)"
            var annotationView = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID) as? MAPinAnnotationView
            if annotationView == nil {
                annotationView = MAPinAnnotationView(annotation: annotation, reuseIdentifier: reuseID)
            } else {
                annotationView?.annotation = annotation
            }
            annotationView?.canShowCallout = true
            annotationView?.animatesDrop = false
            annotationView?.pinColor = kind.pinColor
            return annotationView
        }

        func mapView(_ mapView: MAMapView!, rendererFor overlay: MAOverlay!) -> MAOverlayRenderer! {
            if let renderer = mutedWashRenderer(for: overlay) { return renderer }
            guard let polyline = overlay as? MAPolyline else { return nil }
            if let style = polylinesByID.values.first(where: { $0.overlay === polyline })?.routeStyle {
                return RunRouteGlyph.renderer(for: polyline, style: style, contrast: routeContrast)
            }
            let renderer = MAPolylineRenderer(polyline: polyline)
            let entry = polylinesByID.values.first(where: { $0.overlay === polyline })
            let isPrimary = entry?.isPrimary == true
            renderer?.lineWidth = isPrimary ? 7 : 4
            renderer?.strokeColor = isPrimary ? UIColor.systemBlue : UIColor.systemGray
            return renderer
        }
    }
}

/// SwiftUI owns this stable shell, while MAMapView performs its continuous
/// renderer/layout work as an internal UIKit child. Returning MAMapView itself
/// allows those internal invalidations to propagate to the representable root
/// and can keep AttributeGraph evaluating the entire home page.
final class AMapHostView: UIView {
    let mapView: MAMapView
    /// 审图号（后端 issue #382）。《地图审核管理规定》第二十七条要求标在地图左下角，
    /// 取值是高德 SDK 自带的底图审图号 —— 开了自定义样式（`customMapStyleEnabled`）SDK 会返回 nil，
    /// `AMapApprovalNumberTests` 钉着我们没开。叠在高德 logo 正上方，不和它重叠。
    /// 读屏隐藏：这是给看屏幕的人的合规标注，「关于」页有一份能念的。
    let approvalNumberLabel = UILabel()
    var onLayout: ((MAMapView) -> Void)? // 跑步记录按真实尺寸重新取景（#823 第二轮），见 `AMapContainer+RunRecord.swift`

    init(mapView: MAMapView) {
        self.mapView = mapView
        super.init(frame: .zero)
        clipsToBounds = true
        mapView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mapView)
        NSLayoutConstraint.activate([
            mapView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mapView.topAnchor.constraint(equalTo: topAnchor),
            mapView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        approvalNumberLabel.font = .preferredFont(forTextStyle: .caption2)
        approvalNumberLabel.adjustsFontForContentSizeCategory = true
        approvalNumberLabel.textColor = UIColor(AppColors.textSecondary)
        approvalNumberLabel.isAccessibilityElement = false
        addSubview(approvalNumberLabel)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 开了自定义样式，SDK 的审图号就是 nil，左下角会悄悄变空。真要开，得先拿到自定义样式自己的审图号。
        assert(!mapView.customMapStyleEnabled, "自定义地图样式会让审图号变空（issue #382）")
        if approvalNumberLabel.text == nil {
            approvalNumberLabel.text = AMapManager.mapContentApprovalNumber(from: mapView)
        }
        mapView.layoutIfNeeded()
        let logoSize = mapView.logoSize
        // logo 还没摆好时按左下角 8pt 兜底。
        let logoTop = logoSize == .zero ? bounds.maxY - 4 : mapView.logoCenter.y - logoSize.height / 2
        let logoLeft = logoSize == .zero ? 8 : mapView.logoCenter.x - logoSize.width / 2
        let size = approvalNumberLabel.sizeThatFits(bounds.size)
        approvalNumberLabel.frame = CGRect(
            x: logoLeft,
            y: logoTop - size.height - 2,
            width: min(size.width, max(bounds.width - logoLeft, 0)),
            height: size.height
        )
        onLayout?(mapView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }
}

private extension MapAnnotationKind {
    var pinColor: MAPinAnnotationColor {
        switch self {
        case .orderStart:
            return .red
        case .currentLocation:
            return .green
        case .peer:
            return .purple
        case .generic:
            return .purple
        // 绿起红终是跑步类产品的通用约定，不自创配色。
        case .routeStart:
            return .green
        case .routeEnd:
            return .red
        // 跑后详情的标注走 `RunRouteGlyph` 的自绘图片。
        case .runKilometre, .runRest, .runBubble, .runEndpoint:
            return .purple
        }
    }
}

// MARK: - Map View Wrapper

private extension View {
    /// 装饰用法**不合成**无障碍元素；其余用法维持原来的 label + hint。
    ///
    /// 分两条路而不是「合成之后再 hidden」，是因为后者实测无效 —— 见
    /// `MapViewWrapper.isDecorative` 的说明。
    @ViewBuilder
    func mapAccessibility(isDecorative: Bool) -> some View {
        if isDecorative {
            accessibilityHidden(true)
        } else {
            accessibilityElement(children: .ignore)
                .accessibilityLabel("地图，显示当前位置和订单地点")
                .accessibilityHint("地图为辅助显示，主要操作请使用下方按钮")
        }
    }
}

/// 显示 AMap；仅在 Key 缺失或 UI 测试显式禁用地图时呈现配置故障降级视图。
struct MapViewWrapper: View {
    let centerCoordinate: CLLocationCoordinate2D
    var showsUserLocation: Bool = true
    var annotations: [MapAnnotationItem] = []
    var polylines: [MapPolylineItem] = []
    var zoomLevel: CGFloat = 15.0
    var recenterToken: Int = 0
    var showsCompass: Bool = false
    /// 比例尺。星火页传 false：那一页自己画了「3 公里」的圈，比例尺是重复的噪音。
    var showsScale: Bool = true
    var screenAnchor: CGPoint = CGPoint(x: 0.5, y: 0.5)
    var tracksUserLocation: Bool = true
    var animatesCenterChanges: Bool = true
    var fitEdgePadding = UIEdgeInsets(top: 32, left: 24, bottom: 32, right: 24)

    /// 装饰用法：地图是纯背景（不可交互，且同样的信息在别处有文字版），
    /// 读屏用户不该在遍历里碰到它。
    ///
    /// **它必须在这里生效，而不是由调用方在外面加 `.accessibilityHidden(true)`。**
    /// 下面那条 `.accessibilityElement(children: .ignore)` + `.accessibilityLabel` 会
    /// **合成一个新的无障碍元素**，外层的 `accessibilityHidden` 盖不住它 —— 2026-08-22 在真机上
    /// 实测：`BlindRunnerHomeView.mapBackgroundLayer` 明明写着 `.accessibilityHidden(true)`，
    /// 真 key 构建下 `Other 402x200 «地图，显示当前位置和订单地点»` 照样排在
    /// `blindRunnerHomeScrollView` **前面**。
    ///
    /// 2026-08-14 的 `30b0770` 以为这个问题修好了，是因为它只在 `disableMap: true`（占位图）
    /// 路径上验过，而**生产构建走的是真 key 那条**。修法是根本不合成那个元素 ——
    /// 藏不住一个不存在的元素。底层 `MAMapView` 早就设了
    /// `isAccessibilityElement = false` / `accessibilityElementsHidden = true`（见 makeUIView），
    /// 所以不合成就干净了。
    ///
    /// 只影响无障碍树，视觉完全不变。
    var isDecorative: Bool = false
    var mutedBasemap: Bool = false // 见 `AMapContainer.mutedBasemap`；只有跑步记录的两处地图打开
    var onMetersPerPoint: ((Double) -> Void)? // 见 `AMapContainer.onMetersPerPoint`；只有星火页传
    var showsLiveMotion = false // 见 `AMapContainer.showsLiveMotion`；只有跑步四屏打开

    /// 画不出真地图、只能画 `MapPlaceholderView` 时为 true：缺高德 key，或开发 / 演示构建里 UI 测试关了地图。
    /// 放不下占位文字的小图（`RunRecordListMap`）按它提前换成自己的底块。
    static var showsPlaceholder: Bool {
        #if DEBUG || DEMO
        if ProcessInfo.processInfo.environment["AIDRUN_UI_TEST_DISABLE_MAP"] == "1" { return true }
        #endif
        return !AMapManager.isConfigured
    }

    var body: some View {
        if Self.showsPlaceholder {
            MapPlaceholderView()
                .accessibilityHidden(isDecorative)
        } else {
            AMapContainer(
                centerCoordinate: centerCoordinate,
                showsUserLocation: showsUserLocation,
                annotations: annotations,
                polylines: polylines,
                zoomLevel: zoomLevel,
                recenterToken: recenterToken,
                showsCompass: showsCompass,
                showsScale: showsScale,
                screenAnchor: screenAnchor,
                tracksUserLocation: tracksUserLocation,
                animatesCenterChanges: animatesCenterChanges,
                fitEdgePadding: fitEdgePadding,
                mutedBasemap: mutedBasemap,
                onMetersPerPoint: onMetersPerPoint,
                showsLiveMotion: showsLiveMotion
            )
            .mapAccessibility(isDecorative: isDecorative)
        }
    }
}
