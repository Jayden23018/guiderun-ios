import CoreGraphics
import CoreLocation
import Foundation

// MARK: - 附近：经纬度 → 屏幕

/// 附近那一档的投影。地图不可拖、中心锁在请求坐标上，所以屏幕位置只取决于缩放（每点多少米）。
struct XinghuoNearbyProjection {
    let origin: CLLocationCoordinate2D
    /// 屏幕上「你」所在的点（地图中心）。
    let center: CGPoint
    let metersPerPoint: Double

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let north = (coordinate.latitude - origin.latitude) * XinghuoCopy.metersPerDegreeLatitude
        let east = (coordinate.longitude - origin.longitude) * XinghuoCopy.metersPerDegreeLatitude
            * cos(origin.latitude * .pi / 180)
        return CGPoint(x: center.x + east / metersPerPoint, y: center.y - north / metersPerPoint)
    }

    /// 让 `radiusKm` 那一圈在屏幕上正好 `ringPoints` 那么大的缩放级别。
    ///
    /// Web Mercator：缩放 z 时赤道上每点 156543.03392 / 2^z 米（256 点一块瓦片），纬度越高乘 cos(纬度)。
    /// 高德 iOS 的 `zoomLevel` 用的是同一套尺度；画面以地图回报的 `metersPerPointForCurrentZoom` 为准，
    /// 这个公式只用来选缩放、和地图回报之前（或 UI 测试的占位图）兜底。
    static func zoomLevel(radiusKm: Double, ringPoints: Double, latitude: Double) -> Double {
        let metersPerPoint = radiusKm * 1000 / max(ringPoints, 1)
        return log2(equatorMetersPerPointAtZoomZero * cos(latitude * .pi / 180) / metersPerPoint)
    }

    static func metersPerPoint(zoomLevel: Double, latitude: Double) -> Double {
        equatorMetersPerPointAtZoomZero * cos(latitude * .pi / 180) / pow(2, zoomLevel)
    }

    static let equatorMetersPerPointAtZoomZero = 156_543.033_92
}

// MARK: - 绳：正在同行的一对（示意）

/// 附近地图上一根绳的轨道。**这是示意，不是任何人的位置**：后端只给 `activity.pairsRunning` 一个数，
/// 位置由这里按序号确定性生成 —— 同一个序号每次落在同一处（刷新不跳），不跟路网、不带名字。
///
/// 坐标单位是附近半径：(0, 0) 是「你」，1 是那一圈。
struct XinghuoRopeOrbit: Equatable {
    let centerX: Double
    let centerY: Double
    let radiusX: Double
    let radiusY: Double
    let rotation: Double
    /// 每秒转过的弧度，带正负（顺 / 逆时针）。
    let speed: Double
    let phase: Double
    /// 今天跑完的那几条淡线画多长（弧度）；正在同行的绳不用。
    let arcLength: Double

    /// 轨道上角度 `angle` 处的点（半径单位）。
    func point(at angle: Double) -> CGPoint {
        let x = cos(angle) * radiusX
        let y = sin(angle) * radiusY
        return CGPoint(
            x: centerX + x * cos(rotation) - y * sin(rotation),
            y: centerY + x * sin(rotation) + y * cos(rotation)
        )
    }
}

enum XinghuoRopes {
    /// 最多画几根绳 / 几条淡线。再多就糊成一团，数字在卡片上照实写。
    static let maxPairs = 8
    static let maxTrails = 12

    /// 正在同行的绳。种子只看序号，不看总数：多一对时已有的那几根不挪位置。
    static func pairs(count: Int) -> [XinghuoRopeOrbit] {
        (0..<min(max(count, 0), maxPairs)).map { orbit(seed: "pair-\($0)") }
    }

    /// 今天跑完的淡线。
    static func trails(count: Int) -> [XinghuoRopeOrbit] {
        (0..<min(max(count, 0), maxTrails)).map { orbit(seed: "trail-\($0)") }
    }

    private static func orbit(seed: String) -> XinghuoRopeOrbit {
        var rng = XinghuoRandom(seed: XinghuoRandom.fnv1a(seed))
        // 圆心落在 0.25…0.65 倍半径的环里：既不压在「你」身上，轨道最外沿（+0.28）也不出圈。
        let distance = Double.random(in: 0.25...0.65, using: &rng)
        let angle = Double.random(in: 0..<(2 * .pi), using: &rng)
        let direction: Double = Bool.random(using: &rng) ? 1 : -1
        return XinghuoRopeOrbit(
            centerX: cos(angle) * distance,
            centerY: sin(angle) * distance,
            radiusX: Double.random(in: 0.12...0.28, using: &rng),
            radiusY: Double.random(in: 0.08...0.2, using: &rng),
            rotation: Double.random(in: 0..<Double.pi, using: &rng),
            speed: Double.random(in: 0.1...0.2, using: &rng) * direction,
            phase: Double.random(in: 0..<(2 * .pi), using: &rng),
            arcLength: Double.random(in: 1.2...2.6, using: &rng)
        )
    }
}

/// 可设种子的随机源：`SystemRandomNumberGenerator` 不能设种子，而绳的位置必须每次一样。
struct XinghuoRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        // 线性同余（Knuth MMIX 常数），再把高低位混一下，低位的周期太短。
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }

    /// 字符串 → 种子。**不能用 `String.hashValue`**：它每次启动都加盐，同一根绳会换位置。
    static func fnv1a(_ text: String) -> UInt64 {
        text.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
}

// MARK: - 本市 / 全国：经纬度 → 屏幕

/// 经纬度外接框（度）。
struct XinghuoBounds: Equatable {
    let minLng: Double
    let maxLng: Double
    let minLat: Double
    let maxLat: Double
}

/// 本市和全国那两档的投影。本市底图是高德，区界画在它上面，所以用和高德底图同一套 Web Mercator；
/// 全国不铺底图（只画省界，负责人 2026-11-30），沿用同一套投影。缩放大到一座城、小到全国，纬度跨度大，不能像附近那样当平面算。
///
/// `center` 显示在屏幕上的 `anchor` 处（就是高德的 `screenAnchor`）。
struct XinghuoMercatorProjection {
    let center: CLLocationCoordinate2D
    let anchor: CGPoint
    let zoomLevel: Double

    /// 缩放 `zoomLevel` 时整个世界有多少点宽（256 点一块瓦片）。
    var worldPoints: Double { 256 * pow(2, zoomLevel) }

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let origin = Self.world(center)
        let target = Self.world(coordinate)
        return CGPoint(x: anchor.x + (target.x - origin.x) * worldPoints, y: anchor.y + (target.y - origin.y) * worldPoints)
    }

    /// 让 `bounds` 整个装进 `rect` 的投影：框的中心落在 `rect` 中心。缩放向下取到 0.1 级（保证装得下）。
    static func fitting(_ bounds: XinghuoBounds, in rect: CGRect) -> XinghuoMercatorProjection {
        let topLeft = world(CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.minLng))
        let bottomRight = world(CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.maxLng))
        let width = max(bottomRight.x - topLeft.x, 1e-9)
        let height = max(bottomRight.y - topLeft.y, 1e-9)
        let fit = log2(min(Double(rect.width) / width, Double(rect.height) / height) / 256)
        let middle = CGPoint(x: (topLeft.x + bottomRight.x) / 2, y: (topLeft.y + bottomRight.y) / 2)
        return XinghuoMercatorProjection(center: coordinate(world: middle), anchor: CGPoint(x: rect.midX, y: rect.midY),
                                         zoomLevel: (fit * 10).rounded(.down) / 10)
    }

    /// 同一个中心和锚点，换成地图实际回报的缩放。
    func with(zoomLevel: Double) -> XinghuoMercatorProjection {
        XinghuoMercatorProjection(center: center, anchor: anchor, zoomLevel: zoomLevel)
    }

    /// 地图回报的「每点多少米」（在地图中心那条纬度上）反算缩放级别，公式同 `XinghuoNearbyProjection`。
    static func zoomLevel(metersPerPoint: Double, latitude: Double) -> Double {
        log2(XinghuoNearbyProjection.equatorMetersPerPointAtZoomZero * cos(latitude * .pi / 180) / metersPerPoint)
    }

    /// 0…1 的世界坐标：左上角是西经 180°、北纬约 85°。
    static func world(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
        let sine = sin(coordinate.latitude * .pi / 180)
        return CGPoint(x: (coordinate.longitude + 180) / 360, y: 0.5 - log((1 + sine) / (1 - sine)) / (4 * .pi))
    }

    static func coordinate(world point: CGPoint) -> CLLocationCoordinate2D {
        let latitude = atan(sinh(.pi * (1 - 2 * Double(point.y)))) * 180 / .pi
        return CLLocationCoordinate2D(latitude: latitude, longitude: Double(point.x) * 360 - 180)
    }
}

// MARK: - 本市 / 全国：镜头（单指拖动、双指缩放，backend#378）

/// 本市 / 全国那两档地图看哪里、看多大。中心显示在可见区域（标题和卡片之间）的正中。
struct XinghuoCamera: Equatable {
    var center: CLLocationCoordinate2D
    var zoom: Double

    /// 拖动和缩放的边界：中心留在 `bounds` 里（拖不出这座城市 / 中国），缩放留在 `zoom` 里。
    struct Limits: Equatable {
        let bounds: XinghuoBounds
        let zoom: ClosedRange<Double>
    }

    static func == (lhs: XinghuoCamera, rhs: XinghuoCamera) -> Bool {
        lhs.center.latitude == rhs.center.latitude && lhs.center.longitude == rhs.center.longitude && lhs.zoom == rhs.zoom
    }

    func projection(in visible: CGRect) -> XinghuoMercatorProjection {
        XinghuoMercatorProjection(center: center, anchor: CGPoint(x: visible.midX, y: visible.midY), zoomLevel: zoom)
    }

    /// 手指拖了 `translation` 点：地图跟着手指走（往右拖，看到的是西边）。
    func panned(by translation: CGSize, limits: Limits) -> XinghuoCamera {
        let worldPoints = 256 * pow(2, zoom)
        let world = XinghuoMercatorProjection.world(center)
        let moved = CGPoint(x: world.x - translation.width / worldPoints, y: world.y - translation.height / worldPoints)
        return XinghuoCamera(center: XinghuoMercatorProjection.coordinate(world: moved), zoom: zoom).clamped(to: limits)
    }

    /// 双指缩放 `scale` 倍：两指中间（`pivot`）下面那一点不动。`anchor` 是镜头中心在屏幕上的位置。
    func zoomed(by scale: Double, about pivot: CGPoint, anchor: CGPoint, limits: Limits) -> XinghuoCamera {
        guard scale > 0, scale.isFinite else { return self }
        let target = min(max(zoom + log2(scale), limits.zoom.lowerBound), limits.zoom.upperBound)
        let before = 256 * pow(2, zoom)
        let after = 256 * pow(2, target)
        let world = XinghuoMercatorProjection.world(center)
        let underX = world.x + (pivot.x - anchor.x) / before
        let underY = world.y + (pivot.y - anchor.y) / before
        let moved = CGPoint(x: underX - (pivot.x - anchor.x) / after, y: underY - (pivot.y - anchor.y) / after)
        return XinghuoCamera(center: XinghuoMercatorProjection.coordinate(world: moved), zoom: target).clamped(to: limits)
    }

    func clamped(to limits: Limits) -> XinghuoCamera {
        XinghuoCamera(
            center: CLLocationCoordinate2D(latitude: min(max(center.latitude, limits.bounds.minLat), limits.bounds.maxLat),
                                           longitude: min(max(center.longitude, limits.bounds.minLng), limits.bounds.maxLng)),
            zoom: min(max(zoom, limits.zoom.lowerBound), limits.zoom.upperBound)
        )
    }

    /// 回到初始镜头的「飞行」：中心和缩放一起按 `progress`（0…1，已经缓动过）从 `self` 走到 `target`。
    func interpolated(to target: XinghuoCamera, progress: Double) -> XinghuoCamera {
        let from = XinghuoMercatorProjection.world(center)
        let to = XinghuoMercatorProjection.world(target.center)
        let world = CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
        return XinghuoCamera(center: XinghuoMercatorProjection.coordinate(world: world), zoom: zoom + (target.zoom - zoom) * progress)
    }
}

// MARK: - 本市 / 全国：取景

/// 本市和全国两档地图的可见区域、初始镜头和边界（设计稿 v3；初始镜头的规则是调度会话 2026-11-30 定的，backend#378）。
enum XinghuoRegionLayout {
    /// 全国那一档的取景范围：东经 73°–135°、北纬 18°–53°。
    static let nationBounds = XinghuoBounds(minLng: 73, maxLng: 135, minLat: 18, maxLat: 53)
    /// 你所在的区放在正中时，比「这个区刚好放满」再缩小这么多级：小 1 级就是这个区占可见区域的一半，四周露出邻区。
    static let districtZoomOut = 1.0
    /// 区界还没查完时，以你为中心先看这一级（约 40 公里宽；深圳东西约 80 公里）。查完再换成按区界算的初始镜头。
    static let pendingCityZoom = 10.5
    /// 区界还没查完时，拖动的范围：你周围这么多度（约 40 公里）。
    static let pendingCitySpan = 0.4
    /// 缩放的上下限：比「整座城市 / 全国刚好放满」最多再缩小半级；本市最多放大 4 级（看得清街道），全国比初始镜头最多放大 3 级。
    static let zoomOutAllowance = 0.5
    static let cityZoomInAllowance = 4.0
    static let nationZoomInAllowance = 3.0
    /// 可见区域上下各留的空：上面离标题 8pt，下面留给图例（图例画在可见区域下面 14pt，见 `XinghuoScene.drawLegend`）。
    static let visibleTopGap: CGFloat = 8
    static let legendSpace: CGFloat = 30
    static let horizontalInset: CGFloat = 16
    /// 可见区域至少占屏高这么多。最大字号时标题区和卡片都很高，夹出来的带子可能只剩几点，按它取景整张图会缩成一个点：
    /// 这时退回设计稿的比例（地图被卡片盖住一部分，卡片本身能滚）。
    static let minimumVisibleShare: CGFloat = 0.25

    /// 地图那一块：标题区（`headerBottom`）和卡片顶边（`cardTop`）之间，扣掉图例那一行。坐标是地图层自己的（从屏幕顶算）。
    /// 还没量到时（第一帧）按设计稿 v3 的比例：从屏高 23% 处开始，高 38%。
    static func mapRect(in size: CGSize, headerBottom: CGFloat? = nil, cardTop: CGFloat? = nil) -> CGRect {
        var top = headerBottom.map { $0 + visibleTopGap } ?? size.height * 0.23
        var bottom = cardTop.map { $0 - legendSpace } ?? size.height * 0.61
        if bottom - top < size.height * minimumVisibleShare {
            top = size.height * 0.23
            bottom = size.height * 0.61
        }
        return CGRect(x: horizontalInset, y: top, width: max(size.width - 2 * horizontalInset, 1), height: max(bottom - top, 1))
    }

    /// 本市的初始镜头（负责人 2026-11-30：进这一页时把自己所在的区放在最中间）。
    /// `cityBounds` 只认查完了的区界（不认接口的区列表：契约里它只列有人的区，按它取景会把镜头收紧到那几个区）。
    /// - 知道你在哪个区（`district` 是这个区里你站的那一块的外接框，`XinghuoBoundary.blockBounds`）：这个区在可见区域正中，占一半（`districtZoomOut`），
    ///   但不比「整座城市刚好放满」更小（不设区的城市、区和城市差不多大时就是整座城市）；
    /// - 不知道（没定位、你不在这座城市的任何一个区里）：整座城市居中放满；
    /// - 区界还没查完：以你为中心，先看 `pendingCityZoom`。
    static func cityCamera(cityBounds: XinghuoBounds?, district: XinghuoBounds?, origin: CLLocationCoordinate2D?,
                           in visible: CGRect) -> XinghuoCamera? {
        guard let cityBounds else { return origin.map { XinghuoCamera(center: $0, zoom: pendingCityZoom) } }
        let city = XinghuoMercatorProjection.fitting(cityBounds, in: visible)
        guard let district else { return XinghuoCamera(center: city.center, zoom: city.zoomLevel) }
        let fit = XinghuoMercatorProjection.fitting(district, in: visible)
        return XinghuoCamera(center: fit.center, zoom: max(fit.zoomLevel - districtZoomOut, city.zoomLevel))
    }

    /// 本市的边界：中心不出这座城市（区界的外接框；还没查完时是你周围 `pendingCitySpan`）。
    static func cityLimits(cityBounds: XinghuoBounds?, initial: XinghuoCamera, in visible: CGRect) -> XinghuoCamera.Limits {
        let around = XinghuoBounds(minLng: initial.center.longitude - pendingCitySpan / 2,
                                   maxLng: initial.center.longitude + pendingCitySpan / 2,
                                   minLat: initial.center.latitude - pendingCitySpan / 2,
                                   maxLat: initial.center.latitude + pendingCitySpan / 2)
        // 区界还没查完时你可能站在外接框外（海边、城市边上），也把初始镜头的中心圈进来：一碰不会跳。
        let bounds = cityBounds.map {
            XinghuoBounds(minLng: min($0.minLng, initial.center.longitude), maxLng: max($0.maxLng, initial.center.longitude),
                          minLat: min($0.minLat, initial.center.latitude), maxLat: max($0.maxLat, initial.center.latitude))
        } ?? around
        let fit = cityBounds.map { XinghuoMercatorProjection.fitting($0, in: visible).zoomLevel } ?? initial.zoom
        let lowest = min(initial.zoom, fit) - zoomOutAllowance
        // 城市很大、你所在的区很小时（重庆的渝中区），初始镜头比「放满再放大 4 级」还大：上限跟到初始镜头，一碰不会跳。
        return XinghuoCamera.Limits(bounds: bounds, zoom: lowest...max(fit + cityZoomInAllowance, initial.zoom))
    }

    /// 高德地图最小的缩放级别。全国一档铺了高德底图：镜头比它还小时底图停在这一级，画在上面的「你」和点选会对不上。
    static let mapMinimumZoom = 3.0

    /// 「看全国」的镜头：整个中国在可见区域里居中放满。
    /// 窄屏上「刚好放满」略小于高德的最小级别，这时停在最小级别：新疆和黑龙江的边角稍微出画（不到 5%）。
    static func nationWideCamera(in visible: CGRect) -> XinghuoCamera {
        let fit = XinghuoMercatorProjection.fitting(nationBounds, in: visible)
        return XinghuoCamera(center: fit.center, zoom: max(fit.zoomLevel, mapMinimumZoom))
    }

    /// 有人的城市四周各留它们跨度的这么多：最边上那座城市所在的省不贴着屏幕边。
    static let nationFramePadding = 0.16
    /// 只框住有人的城市时，最多比「整个中国放满」大这么多级。只有一两座城市时框会收成一个点：
    /// 大 2 级时屏宽约 15 个经度，看得见所在的省和邻省。
    static let nationFrameZoomInAllowance = 2.0

    /// 全国的初始镜头（负责人 2026-12-01 选的方向 A）：只框住有人的城市那一片，不放满整个中国。
    /// 整个中国放满时新疆、西藏占掉大半屏，有人的东部省份只有几十点宽。
    /// `places` 是当前这种人不为 0 的城市，加上你的位置。没有城市时就是 `nationWideCamera`。
    /// 不在 `nationBounds` 里的点不算（人在国外、定位漂到境外）：算进去框的中心会落到中国以外，画面里只剩蒙版。
    static func nationCamera(places: [CLLocationCoordinate2D], in visible: CGRect) -> XinghuoCamera {
        let wide = nationWideCamera(in: visible)
        let places = places.filter {
            (nationBounds.minLng...nationBounds.maxLng).contains($0.longitude) && (nationBounds.minLat...nationBounds.maxLat).contains($0.latitude)
        }
        guard let first = places.first else { return wide }
        var minLng = first.longitude, maxLng = first.longitude, minLat = first.latitude, maxLat = first.latitude
        for place in places.dropFirst() {
            minLng = min(minLng, place.longitude)
            maxLng = max(maxLng, place.longitude)
            minLat = min(minLat, place.latitude)
            maxLat = max(maxLat, place.latitude)
        }
        let padLng = (maxLng - minLng) * nationFramePadding, padLat = (maxLat - minLat) * nationFramePadding
        let frame = XinghuoBounds(minLng: minLng - padLng, maxLng: maxLng + padLng, minLat: minLat - padLat, maxLat: maxLat + padLat)
        let fit = XinghuoMercatorProjection.fitting(frame, in: visible)
        return XinghuoCamera(center: fit.center, zoom: min(max(fit.zoomLevel, wide.zoom), wide.zoom + nationFrameZoomInAllowance))
    }

    /// 全国的边界：中心不出中国（`nationBounds`，再并上高德省界实际到的范围，省界里有更南的岛也拖得到）。
    /// 缩小的下限按 `wide`（整个中国放满）算，不按初始镜头：初始镜头只框有人的那一片，要能缩回去看全国。
    static func nationLimits(provinces: [XinghuoBoundary], initial: XinghuoCamera, wide: XinghuoCamera) -> XinghuoCamera.Limits {
        let drawn = XinghuoBounds.enclosing(provinces)
        let bounds = XinghuoBounds(minLng: min(nationBounds.minLng, drawn?.minLng ?? .infinity),
                                   maxLng: max(nationBounds.maxLng, drawn?.maxLng ?? -.infinity),
                                   minLat: min(nationBounds.minLat, drawn?.minLat ?? .infinity),
                                   maxLat: max(nationBounds.maxLat, drawn?.maxLat ?? -.infinity))
        return XinghuoCamera.Limits(bounds: bounds,
                                    zoom: max(wide.zoom - zoomOutAllowance, mapMinimumZoom)...(initial.zoom + nationZoomInAllowance))
    }

    /// 一个边界投到屏幕上：每个环一串点。
    static func screenRings(_ boundary: XinghuoBoundary, projection: XinghuoMercatorProjection) -> [[CGPoint]] {
        boundary.rings.map { ring in
            stride(from: 0, to: ring.count - 1, by: 2).map {
                projection.point(for: CLLocationCoordinate2D(latitude: ring[$0 + 1], longitude: ring[$0]))
            }
        }
    }
}
