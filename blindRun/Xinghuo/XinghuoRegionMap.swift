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
/// 两档的色块都不透明、压在底图的字上面。全国（负责人 2026-12-01）：中国是一层暖米色，省与省之间一条细线，
/// 有人的省是分档色混在米色上的淡色（`AppColors.Xinghuo.nationTierRGB`）。之前 55% 透明的橙色直接盖在道路和地名上，真机上发灰。
/// 中国以内全被色块盖住，以外被蒙版盖住，底图本身看不见了；留着它是因为色块、蒙版要由同一个渲染循环画。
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
    /// 色块的样式，按边界的 `adcode`。压在底图的字上面。
    let fills: [String: Style]
    /// 描边（你所在的、点中的），按 `adcode`。画在色块上面。
    let outlines: [String: Style]
    /// 蒙版：轮廓以外盖上 `maskColor`。nil 不盖。
    var mask: XinghuoBoundary?
    var maskColor: UIColor = .clear
    /// 轮廓以内先垫一层这个颜色（全国没人的省那种暖米色），各省的色块画在它上面。
    /// 省界是一个个查到的，也可能有查不到的：不垫的话缺的那一块会露出底图的道路和地名。
    var landColor: UIColor = .clear
    var onMetersPerPoint: ((Double) -> Void)?

    /// 蒙版那个大方框（度）。全国一档缩到最小时屏幕四角都还在框里；经度不跨 180°。
    static let maskBox = XinghuoBounds(minLng: 20, maxLng: 179.9, minLat: -75, maxLat: 83)

    struct Content {
        var boundaries: [XinghuoBoundary]
        var fills: [String: Style] = [:]
        var outlines: [String: Style] = [:]
    }

    /// 地图上画哪些边界、各用什么颜色。`tiers` 按区的编码（本市）或省的编码前两位（全国）。
    /// 每个区 / 省都画，不透明。本市：没人的区灰色，区与区之间一条底色的缝。
    /// 全国：没人的省暖米色，有人的省是分档色混在米色上，省与省之间一条比米色深一点的细线。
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
            } else {
                content.fills[boundary.adcode] = Style(
                    fill: UIColor(xinghuoRGB: AppColors.Xinghuo.nationTierRGB(tier, metric: tones, isDark: isDark)),
                    stroke: UIColor(xinghuoRGB: pick(AppColors.Xinghuo.nationSeamTone)), lineWidth: 0.7)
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
    /// 洞不单独画成一块：洞里那一块是别的区 / 省，有自己的色块。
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
        private var fillPolygons: [MAPolygon] = []
        private var outlinePolygons: [MAPolygon] = []
        private var landPolygons: [MAPolygon] = []
        private var maskPolygon: MAPolygon?
        private var appliedMask: MaskKey?

        /// 上一次画上去的色块和描边。镜头每帧都变，这几项不变就不动多边形。
        /// 只记会画出来的边界。
        private struct Applied: Equatable {
            let drawn: [String]
            let ringCounts: [String: Int]
            let fills: [String: Style]
            let outlines: [String: Style]
        }

        private struct MaskKey: Equatable {
            let ringCount: Int
            let color: UIColor
            let landColor: UIColor
        }

        func sync(_ map: XinghuoRegionMap, on mapView: MAMapView) {
            let drawn = map.boundaries.filter { map.fills[$0.adcode] != nil || map.outlines[$0.adcode] != nil }
            let next = Applied(drawn: drawn.map(\.adcode),
                               ringCounts: Dictionary(drawn.map { ($0.adcode, $0.rings.count) }, uniquingKeysWith: { first, _ in first }),
                               fills: map.fills, outlines: map.outlines)
            let nextMask = map.mask.map { MaskKey(ringCount: $0.rings.count, color: map.maskColor, landColor: map.landColor) }
            guard next != applied || nextMask != appliedMask else { return }
            // 蒙版变了（只在查到轮廓、换明暗时）连色块一起重建：叠放要保持「垫底 < 色块 < 蒙版 < 描边」，同一层里后加的在上。
            let rebuildsMask = nextMask != appliedMask
            // 只是又到了几个边界（省界每秒到两三个）、已经画上的一样没变：只加新到的，不把全部多边形删了重加。
            let appended = rebuildsMask ? nil : applied.flatMap { Self.appended(from: $0, to: next) }
            applied = next
            appliedMask = nextMask
            remove(&outlinePolygons, from: mapView)
            if appended == nil { remove(&fillPolygons, from: mapView) }
            if rebuildsMask {
                remove(&landPolygons, from: mapView)
                if let old = maskPolygon {
                    mapView.remove(old)
                    styles[ObjectIdentifier(old)] = nil
                }
                maskPolygon = map.mask.flatMap { XinghuoRegionMap.maskPolygon(outline: $0) }
                if let outline = map.mask {
                    landPolygons = add(XinghuoRegionMap.polygons(for: outline), style: Style(fill: map.landColor, stroke: .clear, lineWidth: 0),
                                       level: .aboveLabels, on: mapView)
                }
            }
            for boundary in drawn where appended?.contains(boundary.adcode) ?? true {
                guard let style = map.fills[boundary.adcode] else { continue }
                fillPolygons += add(XinghuoRegionMap.polygons(for: boundary), style: style, level: .aboveLabels, on: mapView)
            }
            // 蒙版盖在底图的字上面（别国的地名也盖掉）。
            if rebuildsMask, let maskPolygon {
                add([maskPolygon], style: Style(fill: map.maskColor, stroke: .clear, lineWidth: 0), level: .aboveLabels, on: mapView)
            }
            // 描边每次重加：它要压在刚加的色块上面，而且只有一两个。
            for boundary in drawn {
                guard let style = map.outlines[boundary.adcode] else { continue }
                outlinePolygons += add(XinghuoRegionMap.polygons(for: boundary), style: style, level: .aboveLabels, on: mapView)
            }
        }

        /// `next` 只比 `previous` 多了几个边界、原有的色块一样没变时，返回新到的编码；否则 nil（整批重画）。
        /// 同一个编码的环数变了（补查到更完整的边界）也算变了。
        private static func appended(from previous: Applied, to next: Applied) -> Set<String>? {
            let old = Set(previous.drawn)
            let new = Set(next.drawn).subtracting(old)
            guard !new.isEmpty, old.isSubset(of: next.drawn), old.allSatisfy({ previous.fills[$0] == next.fills[$0] && previous.ringCounts[$0] == next.ringCounts[$0] }) else { return nil }
            return new
        }

        private func remove(_ polygons: inout [MAPolygon], from mapView: MAMapView) {
            mapView.removeOverlays(polygons)
            for polygon in polygons { styles[ObjectIdentifier(polygon)] = nil }
            polygons = []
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

// 放在这里不放 `AppColors.swift`：那个文件已经到行数上限。
extension AppColors.Xinghuo {
    /// 全国一档中国的底色和省界线（负责人 2026-12-01：照「现状」那张图，暖米色，不要纯灰）。
    /// 有人的省是分档色按 `nationTintShare` 盖在这层底色上混出来的不透明色。
    static let nationLandTone = AppColors.Tone(light: 0xEFEDE6, dark: 0x2B2924)
    static let nationSeamTone = AppColors.Tone(light: 0xD5D2C8, dark: 0x47443C)
    /// 分档色占多少、底色占多少：0.55 时四档还分得清，整张图是淡的暖色。
    static let nationTintShare = 0.55

    /// 全国一档某一档的颜色（0 档是底色本身）。
    static func nationTierRGB(_ tier: Int, metric tones: [AppColors.Tone], isDark: Bool) -> UInt32 {
        let land = isDark ? nationLandTone.dark : nationLandTone.light
        guard tier > 0 else { return land }
        let tint = isDark ? tones[tier - 1].dark : tones[tier - 1].light
        func mix(_ shift: UInt32) -> UInt32 {
            let value = Double((tint >> shift) & 0xFF) * nationTintShare + Double((land >> shift) & 0xFF) * (1 - nationTintShare)
            return UInt32(value.rounded()) << shift
        }
        return mix(16) | mix(8) | mix(0)
    }
}
