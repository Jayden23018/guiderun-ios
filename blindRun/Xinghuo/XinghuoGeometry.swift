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
struct XinghuoBounds {
    let minLng: Double
    let maxLng: Double
    let minLat: Double
    let maxLat: Double
}

/// 本市和全国那两档的投影：底图是高德（负责人 2026-11-30 定，backend#378），柱子画在它上面，
/// 所以用和高德底图同一套 Web Mercator。缩放大到一座城、小到全国，纬度跨度大，不能像附近那样当平面算。
///
/// `center` 显示在屏幕上的 `anchor` 处（就是高德的 `screenAnchor`）。
struct XinghuoMercatorProjection {
    let center: CLLocationCoordinate2D
    let anchor: CGPoint
    let zoomLevel: Double

    /// 高德 3D 地图默认最小缩放级别。全国那一档按框算出来的缩放比它还小，地图会停在这一级。
    /// 柱子用的是地图回报的比例尺（`zoomLevel(metersPerPoint:latitude:)`），所以这个值即使和 SDK 不一致，柱子也照样落在底图上。
    static let minimumZoomLevel = 3.0

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let worldPoints = 256 * pow(2, zoomLevel)
        let origin = Self.world(center)
        let target = Self.world(coordinate)
        return CGPoint(x: anchor.x + (target.x - origin.x) * worldPoints, y: anchor.y + (target.y - origin.y) * worldPoints)
    }

    /// 让 `bounds` 整个装进 `rect` 的投影：框的中心落在 `rect` 中心。缩放向下取到 0.1 级（同一个框反复算出同一个值，
    /// 地图不会被 `.id` 反复重建），且不小于 `minimumZoomLevel`。
    static func fitting(_ bounds: XinghuoBounds, in rect: CGRect) -> XinghuoMercatorProjection {
        let topLeft = world(CLLocationCoordinate2D(latitude: bounds.maxLat, longitude: bounds.minLng))
        let bottomRight = world(CLLocationCoordinate2D(latitude: bounds.minLat, longitude: bounds.maxLng))
        let width = max(bottomRight.x - topLeft.x, 1e-9)
        let height = max(bottomRight.y - topLeft.y, 1e-9)
        let fit = log2(min(Double(rect.width) / width, Double(rect.height) / height) / 256)
        let zoom = max((fit * 10).rounded(.down) / 10, minimumZoomLevel)
        let middle = CGPoint(x: (topLeft.x + bottomRight.x) / 2, y: (topLeft.y + bottomRight.y) / 2)
        return XinghuoMercatorProjection(center: coordinate(world: middle), anchor: CGPoint(x: rect.midX, y: rect.midY), zoomLevel: zoom)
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

// MARK: - 本市 / 全国：取景

/// 本市和全国两档地图放在屏幕哪一块、取多大的范围。区和省的色块画在这一块里（设计稿 v3）。
enum XinghuoRegionLayout {
    /// 全国那一档的取景范围：东经 73°–135°、北纬 18°–53°。
    static let nationBounds = XinghuoBounds(minLng: 73, maxLng: 135, minLat: 18, maxLat: 53)
    /// 本市取景框四周补的经纬度：区界还没查到、只有各区代表点时，外接框太紧（只有一个区时还会退化成一个点）。
    static let cityPadding = 0.025

    /// 标题和范围按钮下面、卡片上面那一块（设计稿 v3 地图从屏高约 20% 处开始，一直铺到卡片上沿）。
    /// 高度 38%：默认字号下卡片约从 68% 处开始，图例画在这块下面 14pt，正好在卡片上面。
    static func mapRect(in size: CGSize) -> CGRect {
        CGRect(x: 16, y: size.height * 0.23, width: max(size.width - 32, 1), height: size.height * 0.38)
    }

    /// 本市的取景范围：区界查到了就用区界的外接框，没查到用各区代表点的外接框（四周补 `cityPadding`）。都没有时为 nil。
    static func cityBounds(boundaries: [XinghuoBoundary], districts: [XinghuoSnapshot.Region]) -> XinghuoBounds? {
        if let bounds = XinghuoBounds.enclosing(boundaries) { return bounds }
        guard let minLng = districts.map(\.lng).min(), let maxLng = districts.map(\.lng).max(),
              let minLat = districts.map(\.lat).min(), let maxLat = districts.map(\.lat).max() else { return nil }
        return XinghuoBounds(minLng: minLng - cityPadding, maxLng: maxLng + cityPadding,
                             minLat: minLat - cityPadding, maxLat: maxLat + cityPadding)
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
