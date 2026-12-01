import CoreLocation
import SwiftUI

// 星火页「本市」「全国」的镜头：初始镜头、拖动和缩放的边界、回到原位（负责人 2026-11-30 真机反馈，backend#378）。
// 纯计算在 `XinghuoRegionLayout` / `XinghuoCamera`（单测覆盖）；这里把它们接到页面状态上。
extension XinghuoMapView {
    /// 地图的可见区域（地图层自己的坐标）：标题区和卡片之间。
    func visibleRect(_ proxy: GeometryProxy) -> CGRect {
        let top = proxy.frame(in: .global).minY
        return XinghuoRegionLayout.mapRect(in: proxy.size, headerBottom: edges.headerBottom.map { $0 - top },
                                           cardTop: edges.cardTop.map { $0 - top })
    }

    /// 刚打开（或回到原位）时的镜头。本市只认查完了的区界（`cityExtent`），不认接口的区列表。
    func initialCamera(_ scope: XinghuoScope, visible: CGRect) -> XinghuoCamera? {
        switch scope {
        case .nearby: return nil
        case .city:
            guard viewModel.snapshot?.city != nil else { return nil }
            return XinghuoRegionLayout.cityCamera(cityBounds: viewModel.cityExtent, district: viewModel.mineDistrictBounds,
                                                  origin: viewModel.origin, in: visible)
        case .nation:
            guard let snapshot = viewModel.snapshot else { return nil }
            return XinghuoRegionLayout.nationCamera(places: nationPlaces(snapshot), in: visible)
        }
    }

    /// 全国初始镜头要框住的点：当前这种人不为 0 的城市，加上你的位置。
    private func nationPlaces(_ snapshot: XinghuoSnapshot) -> [CLLocationCoordinate2D] {
        let cities = snapshot.nation.cities.filter { (viewModel.metric == .volunteers ? $0.volunteers : $0.runners) > 0 }
        return cities.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) } + [viewModel.origin].compactMap { $0 }
    }

    func limits(_ scope: XinghuoScope, initial: XinghuoCamera, visible: CGRect) -> XinghuoCamera.Limits {
        scope == .nation
            ? XinghuoRegionLayout.nationLimits(provinces: viewModel.provinceBoundaries, initial: initial,
                                               wide: XinghuoRegionLayout.nationWideCamera(in: visible))
            : XinghuoRegionLayout.cityLimits(cityBounds: viewModel.cityExtent, initial: initial, in: visible)
    }

    /// 没拖过时镜头停在哪：初始镜头；全国点了「看全国」以后是整个中国。
    private func restingCamera(_ scope: XinghuoScope, visible: CGRect) -> XinghuoCamera? {
        guard let initial = initialCamera(scope, visible: visible) else { return nil }
        return scope == .nation && isWholeNation ? XinghuoRegionLayout.nationWideCamera(in: visible) : initial
    }

    /// 这一刻的镜头：飞行途中按时间插值；拖过就用拖到的；否则是 `restingCamera`。
    func camera(_ scope: XinghuoScope, visible: CGRect, at date: Date) -> XinghuoCamera? {
        guard let resting = restingCamera(scope, visible: visible) else { return nil }
        if let flight, flight.scope == scope {
            let progress = XinghuoScene.ease(date.timeIntervalSince(flight.start) / Self.flightDuration)
            return flight.from.interpolated(to: resting, progress: progress)
        }
        return movedCameras[scope] ?? resting
    }

    /// 写字、画「你」和点选用的投影：按地图回报的比例尺校正（地图实际停在哪一级就按哪一级）。
    func projection(_ scope: XinghuoScope, visible: CGRect, at date: Date) -> XinghuoMercatorProjection? {
        guard let request = camera(scope, visible: visible, at: date)?.projection(in: visible) else { return nil }
        guard let reported = reportedScales[scope], reported.zoom == request.zoomLevel else { return request }
        return request.with(zoomLevel: XinghuoMercatorProjection.zoomLevel(metersPerPoint: reported.metersPerPoint,
                                                                          latitude: request.center.latitude))
    }

    /// 本市各区、全国各省和「你」投到这一刻的镜头上。
    struct RegionInputs {
        var city: [XinghuoScene.Region] = []
        var nation: [XinghuoScene.Region] = []
        var cityMe: CGPoint?
        var nationMe: (point: CGPoint, city: String)?
    }

    func regionInputs(visible: CGRect, at date: Date) -> RegionInputs {
        guard let snapshot = viewModel.snapshot else { return RegionInputs() }
        var inputs = RegionInputs()
        if let city = snapshot.city, let projection = projection(.city, visible: visible, at: date) {
            inputs.city = XinghuoScene.cityRegions(viewModel.cityBoundaries, city: city, metric: viewModel.metric, projection: projection,
                                                   me: viewModel.origin)
            inputs.cityMe = viewModel.origin.map { projection.point(for: $0) }
        }
        if let projection = projection(.nation, visible: visible, at: date) {
            // 你所在的城市不在 `nation.cities` 里（那里还没有人，或后端还没查到代表点）时，点落在请求坐标上。
            if let city = snapshot.city {
                let mine = snapshot.nation.cities.first { $0.adcode == city.adcode }
                let coordinate = mine.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) } ?? viewModel.origin
                inputs.nationMe = coordinate.map { (projection.point(for: $0), city.name) }
            }
            inputs.nation = XinghuoScene.nationRegions(viewModel.provinceBoundaries, cities: snapshot.nation.cities,
                                                       metric: viewModel.metric, projection: projection, me: inputs.nationMe?.point)
        }
        return inputs
    }

    func pan(by translation: CGSize, visible: CGRect) {
        let scope = viewModel.scope
        guard let current = camera(scope, visible: visible, at: Date()), let initial = initialCamera(scope, visible: visible) else { return }
        let next = current.panned(by: translation, limits: limits(scope, initial: initial, visible: visible))
        // 撞到边界、镜头没动时不记：不然「回到原位」平白出现。
        guard next != current else { return }
        flight = nil
        movedCameras[scope] = next
    }

    func pinch(by scale: Double, at pivot: CGPoint, visible: CGRect) {
        let scope = viewModel.scope
        guard let current = camera(scope, visible: visible, at: Date()), let initial = initialCamera(scope, visible: visible) else { return }
        let next = current.zoomed(by: scale, about: pivot, anchor: CGPoint(x: visible.midX, y: visible.midY),
                                  limits: limits(scope, initial: initial, visible: visible))
        guard next != current else { return }
        flight = nil
        movedCameras[scope] = next
    }

    /// 点中哪个区 / 省就选它，点在区外（海上、外省）回到全市 / 全国。拖动、捏合不会走到这里（`XinghuoMapGestures`）。
    func tap(at point: CGPoint, visible: CGRect) {
        let inputs = regionInputs(visible: visible, at: Date())
        let regions = viewModel.scope == .city ? inputs.city : inputs.nation
        select(adcode: regions.first { $0.path.contains(point, eoFill: true) }?.code)
    }

    var hasMovedCamera: Bool { movedCameras[viewModel.scope] != nil || (viewModel.scope == .nation && isWholeNation) }

    /// 「看全国」只在全国一档、初始镜头没有框住整个中国、现在也不是整个中国时出现。
    var canShowWholeNation: Bool {
        guard viewModel.scope == .nation, !isWholeNation, let initial = initialCamera(.nation, visible: lastVisible) else { return false }
        return initial.zoom > XinghuoRegionLayout.nationWideCamera(in: lastVisible).zoom
    }

    /// 回到刚打开时的镜头。减弱动态效果时直接跳回，不飞。
    func resetCamera() {
        let scope = viewModel.scope
        guard hasMovedCamera, let from = camera(scope, visible: lastVisible, at: Date()) else { return }
        movedCameras[scope] = nil
        isWholeNation = false
        fly(from: from, scope: scope)
    }

    /// 全国一档缩小到整个中国。减弱动态效果时直接跳过去。
    func showWholeNation() {
        guard let from = camera(.nation, visible: lastVisible, at: Date()) else { return }
        movedCameras[.nation] = nil
        isWholeNation = true
        fly(from: from, scope: .nation)
    }

    private func fly(from: XinghuoCamera, scope: XinghuoScope) {
        guard !reduceMotion else {
            flight = nil
            return
        }
        let start = Date()
        flight = CameraFlight(scope: scope, from: from, start: start)
        Task {
            try? await Task.sleep(nanoseconds: UInt64((Self.flightDuration + 0.05) * 1_000_000_000))
            if flight?.start == start { flight = nil }
        }
    }
}
