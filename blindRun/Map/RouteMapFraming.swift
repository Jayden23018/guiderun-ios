import CoreGraphics
import CoreLocation

/// 小地图的取景：按路线外框自己算缩放级别和中心，建地图时一次传进 `MapViewWrapper(zoomLevel:)`（#1004）。
///
/// 🔴 小地图不要靠 `MapPolylineItem.isPrimary` 的自动取景（`AMapContainer.fitPrimary` → `setVisibleMapRect`）。
/// 真机上它在小图里不生效：陪跑员首页 140pt 高的卡片图（2026-11-04）、跑步记录列表 88pt 的小图（2026-11-22）
/// 都停在默认 15 级，路线出框。推迟到地图有尺寸再取景（`refitPrimaryIfSizeChanged`）也没用。根因没查清，
/// 见记忆 `amap-primary-route-fit-not-applied-on-small-map`。自动取景只留给跑后详情的通栏大图，那里实测正常。
///
/// 用到它的：陪跑员首页最近陪跑卡、跑者订单页地图、跑步记录列表小图、跑者完成页路线小图。
nonisolated enum RouteMapFraming {
    /// 18 级已经看得到楼栋，再大没有意义；很短的路线停在这里。
    static let maximumZoom: CGFloat = 18
    /// 高德支持的最小级别。
    static let minimumZoom: CGFloat = 3

    /// 让整条路线落在 `size` 减去四边 `padding` 的框里的最大缩放级别。
    ///
    /// 高德与常见网络地图同一套墨卡托分级：z 级下每个点代表 `156543.03 × cos(纬度) / 2^z` 米。
    /// 南北、东西分别算出放得下的级别，取较小的那个，再夹在 3–18 级。没有点时给 18 级。
    static func zoomLevel(fitting coordinates: [CLLocationCoordinate2D], in size: CGSize, padding: CGFloat) -> CGFloat {
        let lats = coordinates.map(\.latitude)
        let lngs = coordinates.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLng = lngs.min(), let maxLng = lngs.max() else {
            return maximumZoom
        }
        let metresPerDegree = 111_320.0
        let cosLat = cos((minLat + maxLat) / 2 * .pi / 180)
        let spanNorthSouth = (maxLat - minLat) * metresPerDegree
        let spanEastWest = (maxLng - minLng) * metresPerDegree * cosLat
        let usableWidth = max(1, Double(size.width - 2 * padding))
        let usableHeight = max(1, Double(size.height - 2 * padding))
        func zoom(span: Double, points: Double) -> Double {
            span > 0 ? log2(156_543.03 * cosLat * points / span) : Double(maximumZoom)
        }
        let fitted = min(zoom(span: spanEastWest, points: usableWidth), zoom(span: spanNorthSouth, points: usableHeight))
        return CGFloat(min(Double(maximumZoom), max(Double(minimumZoom), fitted)))
    }

    /// 路线外框的中心。和 `zoomLevel` 按同一个外框算，两者合起来，整条路线居中落在框里。没有点时给 (0, 0)。
    static func center(of coordinates: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D {
        let lats = coordinates.map(\.latitude)
        let lngs = coordinates.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLng = lngs.min(), let maxLng = lngs.max() else {
            return CLLocationCoordinate2D()
        }
        return CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
    }
}
