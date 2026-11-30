import CoreLocation
import MAMapKit
import SwiftUI
import UIKit

/// 星火页「本市」「全国」的地图：高德底图，区 / 省的色块是地图自己的多边形（`MAPolygon`）。
///
/// 为什么色块不再由 `Canvas` 画在地图上面（负责人 2026-11-30 真机反馈「上面有一层贴图晃着、贴得不紧、不是一体的」）：
/// 底图由高德在自己的渲染循环里画，`Canvas` 由 SwiftUI 画，两边不是同一帧，拖动和缩放时色块会相对底图滑动。
/// 色块交给高德画以后，它和底图在同一帧里出来。名字、人数和「你」的点仍由 `XinghuoScene` 画在上面。
///
/// 全国一档还有一块蒙版：一个大方框挖掉中国的轮廓，填页面底色，盖在底图的字上面。这样只露出中国（负责人：「只显示中国」）。
///
/// 镜头仍由我们驱动（`XinghuoCamera`）：地图自己的手势全关，每次更新对齐中心和缩放。
struct XinghuoRegionMap: UIViewRepresentable {
    struct Style: Equatable {
        var fill: UIColor
        var stroke: UIColor
        var lineWidth: CGFloat
    }

    /// 镜头：`center` 显示在 `anchor`（地图自己的坐标）处。
    let projection: XinghuoMercatorProjection
    let size: CGSize
    let boundaries: [XinghuoBoundary]
    /// 色块的样式，按边界的 `adcode`。没有这一项的边界不画（全国没有人的省：直接露出底图）。
    let fills: [String: Style]
    /// 描边（你所在的、点中的），按 `adcode`。画在色块和底图的字上面。
    let outlines: [String: Style]
    /// 色块压在底图的字上面（本市：色块是主体）还是下面（全国：半透明，地名还看得见）。
    let fillsAboveLabels: Bool
    /// 蒙版：轮廓以外盖上 `maskColor`。nil 不盖。
    var mask: XinghuoBoundary?
    var maskColor: UIColor = .clear
    var onMetersPerPoint: ((Double) -> Void)?

    /// 蒙版那个大方框（度）。全国一档缩到最小时屏幕四角都还在框里；经度不跨 180°。
    static let maskBox = XinghuoBounds(minLng: 20, maxLng: 179.9, minLat: -75, maxLat: 83)

    /// 全国有人的省盖在底图上的那层颜色有多实：0.55 时四档还分得清，底下的地形和地名也还看得见。
    // ponytail: 真机前的起始值，看不清地名往下调，四档分不清往上调。
    static let nationFillAlpha: CGFloat = 0.55

    struct Content {
        var boundaries: [XinghuoBoundary]
        var fills: [String: Style] = [:]
        var outlines: [String: Style] = [:]
    }

    /// 地图上画哪些边界、各用什么颜色。`tiers` 按区的编码（本市）或省的编码前两位（全国）。
    /// 本市：每个区都画，不透明，没人的区灰色，区与区之间一条底色的缝。
    /// 全国：只有有人的省盖一层半透明的颜色，没人的省直接露出底图（负责人 2026-11-30 选的）。
    /// 你所在的、点中的另描一圈藏青，点中的更粗。
    static func content(boundaries: [XinghuoBoundary], isCity: Bool, tiers: [String: Int], mine: String?, selected: String?,
                        metric: XinghuoMetric, isDark: Bool) -> Content {
        func pick(_ tone: AppColors.Tone) -> UInt32 { isDark ? tone.dark : tone.light }
        let tones = metric == .volunteers ? AppColors.Xinghuo.volunteerTierTones : AppColors.Xinghuo.runnerTierTones
        let navy = UIColor(xinghuoRGB: pick(AppColors.Xinghuo.highlightTone))
        let seam = UIColor(xinghuoRGB: isDark ? AppColors.Flow.pageTone.dark : AppColors.Flow.surfaceTone.light)
        var content = Content(boundaries: boundaries)
        for boundary in boundaries {
            let code = isCity ? boundary.adcode : XinghuoChoropleth.provinceCode(boundary.adcode)
            let tier = tiers[code] ?? 0
            if isCity {
                let rgb = tier > 0 ? pick(tones[tier - 1]) : pick(AppColors.Xinghuo.emptyTierTone)
                content.fills[boundary.adcode] = Style(fill: UIColor(xinghuoRGB: rgb), stroke: seam, lineWidth: 1.4)
            } else if tier > 0 {
                content.fills[boundary.adcode] = Style(fill: UIColor(xinghuoRGB: pick(tones[tier - 1]), alpha: nationFillAlpha),
                                                       stroke: seam.withAlphaComponent(0.9), lineWidth: 0.8)
            }
            if code == selected || code == mine {
                content.outlines[boundary.adcode] = Style(fill: .clear, stroke: navy, lineWidth: code == selected ? 3 : 2)
            }
        }
        return content
    }

    /// 没有高德 key（UI 测试构建、Mock）或 UI 测试关了地图时不建地图：这两档只剩卡片和排行。
    static var isAvailable: Bool {
        #if DEBUG || DEMO
        if ProcessInfo.processInfo.environment["AIDRUN_UI_TEST_DISABLE_MAP"] == "1" { return false }
        #endif
        return AMapManager.isConfigured
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AMapHostView {
        let mapView = MAMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = false
        mapView.showsCompass = false
        mapView.showsScale = false
        // 手势在 `XinghuoMapGestures`：镜头由我们算，地图只跟着走。
        mapView.isScrollEnabled = false
        mapView.isZoomEnabled = false
        mapView.isRotateEnabled = false
        mapView.isRotateCameraEnabled = false
        mapView.maxRenderFrame = 60
        mapView.minZoomLevel = CGFloat(XinghuoRegionLayout.mapMinimumZoom)
        mapView.isAllowDecreaseFrame = true
        mapView.runLoopMode = .default
        mapView.isAccessibilityElement = false
        mapView.accessibilityElementsHidden = true
        mapView.mapType = AMapContainer.mapType(isDark: context.environment.colorScheme == .dark)
        mapView.setZoomLevel(CGFloat(projection.zoomLevel), animated: false)
        mapView.screenAnchor = screenAnchor
        mapView.setCenter(projection.center, animated: false)
        context.coordinator.isDark = context.environment.colorScheme == .dark
        return AMapHostView(mapView: mapView)
    }

    func updateUIView(_ hostView: AMapHostView, context: Context) {
        let mapView = hostView.mapView
        let coordinator = context.coordinator
        coordinator.onMetersPerPoint = onMetersPerPoint
        let isDark = context.environment.colorScheme == .dark
        if coordinator.isDark != isDark {
            coordinator.isDark = isDark
            mapView.mapType = AMapContainer.mapType(isDark: isDark)
        }
        if abs(Double(mapView.zoomLevel) - projection.zoomLevel) > 0.001 {
            mapView.setZoomLevel(CGFloat(projection.zoomLevel), animated: false)
        }
        let anchor = screenAnchor
        if abs(mapView.screenAnchor.x - anchor.x) > 0.001 || abs(mapView.screenAnchor.y - anchor.y) > 0.001 {
            mapView.screenAnchor = anchor
        }
        let current = mapView.centerCoordinate
        if abs(current.latitude - projection.center.latitude) > 1e-7 || abs(current.longitude - projection.center.longitude) > 1e-7 {
            mapView.setCenter(projection.center, animated: false)
        }
        coordinator.sync(self, on: mapView)
    }

    static func dismantleUIView(_ hostView: AMapHostView, coordinator: Coordinator) {
        hostView.mapView.delegate = nil
        hostView.mapView.removeOverlays(hostView.mapView.overlays)
    }

    private var screenAnchor: CGPoint {
        CGPoint(x: projection.anchor.x / max(size.width, 1), y: projection.anchor.y / max(size.height, 1))
    }

    /// 一个边界拆成地图多边形：外圈各一个，套在外圈里的环是它的洞（飞地）。
    /// 洞不单独画成一块：全国是半透明色，叠两层颜色会变深。
    static func polygons(for boundary: XinghuoBoundary) -> [MAPolygon] {
        let rings = boundary.rings.filter { $0.count >= 6 }.sorted { abs(XinghuoBoundary.area($0)) > abs(XinghuoBoundary.area($1)) }
        var outers: [(ring: [Double], holes: [[Double]])] = []
        for ring in rings {
            let first = CLLocationCoordinate2D(latitude: ring[1], longitude: ring[0])
            if let index = outers.firstIndex(where: { single(boundary, $0.ring).contains(first) }) {
                // 洞里再套一块（飞地里的飞地）不加：高德的洞不支持嵌套。
                if !outers[index].holes.contains(where: { single(boundary, $0).contains(first) }) { outers[index].holes.append(ring) }
            } else {
                outers.append((ring, []))
            }
        }
        return outers.compactMap { outer in
            guard let polygon = makePolygon(outer.ring) else { return nil }
            let holes = outer.holes.compactMap { makePolygon($0) }
            if !holes.isEmpty { polygon.hollowShapes = holes }
            return polygon
        }
    }

    /// 蒙版：大方框，中国的每一块是一个洞。
    static func maskPolygon(outline: XinghuoBoundary) -> MAPolygon? {
        let box = maskBox
        guard let polygon = makePolygon([box.minLng, box.minLat, box.maxLng, box.minLat, box.maxLng, box.maxLat, box.minLng, box.maxLat]) else {
            return nil
        }
        // 高德的洞不支持嵌套：套在别的环里面的环（岛上的湖、飞地）不要，只留最外面那一圈。
        let rings = outline.rings.filter { $0.count >= 6 }.sorted { abs(XinghuoBoundary.area($0)) > abs(XinghuoBoundary.area($1)) }
        var outers: [[Double]] = []
        for ring in rings {
            let first = CLLocationCoordinate2D(latitude: ring[1], longitude: ring[0])
            if !outers.contains(where: { single(outline, $0).contains(first) }) { outers.append(ring) }
        }
        polygon.hollowShapes = outers.compactMap { makePolygon($0) }
        return polygon
    }

    private static func makePolygon(_ ring: [Double]) -> MAPolygon? {
        var coordinates = stride(from: 0, to: ring.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: ring[$0 + 1], longitude: ring[$0]) }
        return MAPolygon(coordinates: &coordinates, count: UInt(coordinates.count))
    }

    private static func single(_ boundary: XinghuoBoundary, _ ring: [Double]) -> XinghuoBoundary {
        XinghuoBoundary(adcode: boundary.adcode, name: boundary.name, centerLat: boundary.centerLat, centerLng: boundary.centerLng, rings: [ring])
    }

    final class Coordinator: NSObject, MAMapViewDelegate {
        var isDark = false
        var onMetersPerPoint: ((Double) -> Void)?
        private var styles: [ObjectIdentifier: Style] = [:]
        private var applied: Applied?
        private var regionPolygons: [MAPolygon] = []
        private var maskPolygon: MAPolygon?
        private var appliedMask: MaskKey?

        /// 上一次画上去的色块和描边。镜头每帧都变，这几项不变就不动多边形。
        /// 只记会画出来的边界：全国没人的省不画，它们的边界一个个到达时不用重建。
        private struct Applied: Equatable {
            let drawn: [String]
            let ringCount: Int
            let fills: [String: Style]
            let outlines: [String: Style]
            let fillsAboveLabels: Bool
        }

        private struct MaskKey: Equatable {
            let ringCount: Int
            let color: UIColor
        }

        func sync(_ map: XinghuoRegionMap, on mapView: MAMapView) {
            let drawn = map.boundaries.filter { map.fills[$0.adcode] != nil || map.outlines[$0.adcode] != nil }
            let next = Applied(drawn: drawn.map(\.adcode), ringCount: drawn.reduce(0) { $0 + $1.rings.count },
                               fills: map.fills, outlines: map.outlines, fillsAboveLabels: map.fillsAboveLabels)
            let nextMask = map.mask.map { MaskKey(ringCount: $0.rings.count, color: map.maskColor) }
            guard next != applied || nextMask != appliedMask else { return }
            // 蒙版变了（只在查到轮廓、换明暗时）连色块一起重建：叠放要保持「色块 < 蒙版 < 描边」，同一层里后加的在上。
            let rebuildsMask = nextMask != appliedMask
            applied = next
            appliedMask = nextMask
            mapView.removeOverlays(regionPolygons)
            for polygon in regionPolygons { styles[ObjectIdentifier(polygon)] = nil }
            regionPolygons = []
            if rebuildsMask {
                if let old = maskPolygon {
                    mapView.remove(old)
                    styles[ObjectIdentifier(old)] = nil
                }
                maskPolygon = map.mask.flatMap { XinghuoRegionMap.maskPolygon(outline: $0) }
            }
            for boundary in drawn {
                guard let style = map.fills[boundary.adcode] else { continue }
                regionPolygons += add(XinghuoRegionMap.polygons(for: boundary), style: style,
                                      level: map.fillsAboveLabels ? .aboveLabels : .aboveRoads, on: mapView)
            }
            // 蒙版盖在底图的字上面（别国的地名也盖掉）。
            if rebuildsMask, let maskPolygon {
                add([maskPolygon], style: Style(fill: map.maskColor, stroke: .clear, lineWidth: 0), level: .aboveLabels, on: mapView)
            }
            for boundary in drawn {
                guard let style = map.outlines[boundary.adcode] else { continue }
                regionPolygons += add(XinghuoRegionMap.polygons(for: boundary), style: style, level: .aboveLabels, on: mapView)
            }
        }

        @discardableResult
        private func add(_ polygons: [MAPolygon], style: Style, level: MAOverlayLevel, on mapView: MAMapView) -> [MAPolygon] {
            for polygon in polygons {
                styles[ObjectIdentifier(polygon)] = style
                mapView.add(polygon, level: level)
            }
            return polygons
        }

        func mapView(_ mapView: MAMapView!, rendererFor overlay: MAOverlay!) -> MAOverlayRenderer! {
            guard let polygon = overlay as? MAPolygon, let style = styles[ObjectIdentifier(polygon)] else { return nil }
            let renderer = MAPolygonRenderer(polygon: polygon)
            renderer?.fillColor = style.fill
            renderer?.strokeColor = style.stroke
            renderer?.lineWidth = style.lineWidth
            renderer?.lineJoinType = kMALineJoinRound
            return renderer
        }

        func mapView(_ mapView: MAMapView!, regionDidChangeAnimated animated: Bool) {
            onMetersPerPoint?(mapView.metersPerPointForCurrentZoom)
        }
    }
}

extension UIColor {
    /// `AppColors.Tone` 里的 0xRRGGBB。
    convenience init(xinghuoRGB rgb: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
    }
}
