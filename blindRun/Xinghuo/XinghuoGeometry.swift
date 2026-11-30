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

// MARK: - 本市 / 全国：光柱

/// 一根光柱在屏幕上的样子。位置是柱脚（底座中心）。
struct XinghuoPillar: Equatable {
    let region: XinghuoSnapshot.Region
    let base: CGPoint
    /// 柱高（pt）。0 = 这里还没有人，只画底座。
    let height: CGFloat
}

enum XinghuoPillarLayout {
    /// 全国那一档的取景范围：东经 73°–135°、北纬 18°–53°（设计稿同值）。
    static let nationBounds = XinghuoBounds(minLng: 73, maxLng: 135, minLat: 18, maxLat: 53)
    /// 柱子最矮多高（有人时），免得 1 个人的柱子看不见。
    static let minimumHeight: CGFloat = 14
    /// 本市取景框四周补的经纬度：只有一个区（或全挤在一处）时外接框退化成一个点，补上它才有缩放可算。
    static let cityPadding = 0.025

    /// 本市的各区装进屏幕中部偏下（贴近卡片，设计稿同）。右边多留 64pt 给名字（名字画在柱顶右侧）。
    static func cityRect(in size: CGSize) -> CGRect {
        CGRect(x: 28, y: size.height * 0.33, width: size.width - 92, height: size.height * 0.3)
    }

    /// 全国比本市低一点，柱子长上去不碰范围按钮。
    static func nationRect(in size: CGSize) -> CGRect {
        CGRect(x: 28, y: size.height * 0.36, width: size.width - 92, height: size.height * 0.27)
    }

    /// 柱子最高多高：本市占屏幕高度的 17%（比设计稿的 13% 高一点，填满标题和卡片之间的空当），全国 12%。
    static func maxHeight(_ scope: XinghuoScope, in size: CGSize) -> CGFloat {
        size.height * (scope == .city ? 0.17 : 0.12)
    }

    /// 本市的取景范围：各区代表点的外接框。没有区时为 nil。
    static func cityBounds(_ districts: [XinghuoSnapshot.Region]) -> XinghuoBounds? {
        guard let minLng = districts.map(\.lng).min(), let maxLng = districts.map(\.lng).max(),
              let minLat = districts.map(\.lat).min(), let maxLat = districts.map(\.lat).max() else { return nil }
        return XinghuoBounds(minLng: minLng - cityPadding, maxLng: maxLng + cityPadding,
                             minLat: minLat - cityPadding, maxLat: maxLat + cityPadding)
    }

    /// 柱高按陪跑员数的平方根：一座城 400 人、另一座 4 人时，前者不至于把后者压成看不见的一条。
    static func height(volunteers: Int, maxVolunteers: Int, maxHeight: CGFloat) -> CGFloat {
        guard volunteers > 0, maxVolunteers > 0 else { return 0 }
        let share = (Double(volunteers) / Double(maxVolunteers)).squareRoot()
        return minimumHeight + (maxHeight - minimumHeight) * CGFloat(min(share, 1))
    }

    /// 柱脚落在每个区 / 每座城的坐标上（和底图同一个投影）。
    static func pillars(_ regions: [XinghuoSnapshot.Region], projection: XinghuoMercatorProjection,
                        maxHeight: CGFloat) -> [XinghuoPillar] {
        let maxVolunteers = regions.map(\.volunteers).max() ?? 0
        return regions.map { region in
            XinghuoPillar(
                region: region,
                base: projection.point(for: CLLocationCoordinate2D(latitude: region.lat, longitude: region.lng)),
                height: height(volunteers: region.volunteers, maxVolunteers: maxVolunteers, maxHeight: maxHeight)
            )
        }
        // 远的（屏幕上靠上的）先画，近的压在前面。
        .sorted { $0.base.y < $1.base.y }
    }
}
