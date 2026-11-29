import CoreLocation
import Foundation

extension MockAPIClient {
    /// 星火页快照（backend#378）。不是这条路径时返回 `nil`，交回主路由。
    ///
    /// 数据是 `XinghuoSnapshot.sample`，附近的片区围着请求坐标摆。不带坐标时 `nearby` / `city` 为 `null`，同契约。
    /// `AIDRUN_MOCK_XINGHUO`：`sparse` / `busy` 换人数档，`fail` 演加载失败（500），`offline` 演没网。
    func routeXinghuo(method: HTTPMethod, path: String, query: [String: String]?) throws -> Any? {
        guard path == "/api/xinghuo/snapshot", method == .get else { return nil }
        guard mockToken != nil, !isAccountDeleted else { throw APIError.unauthorized }
        let mode = ProcessInfo.processInfo.environment["AIDRUN_MOCK_XINGHUO"]
        switch mode {
        case "fail":
            throw APIError.unknown(statusCode: 500)
        case "offline":
            throw APIError.networkError(URLError(.notConnectedToInternet))
        default:
            let origin = query.flatMap { query -> CLLocationCoordinate2D? in
                guard let lat = query["lat"].flatMap(Double.init), let lng = query["lng"].flatMap(Double.init) else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lng)
            }
            return XinghuoSnapshot.sample(mode.flatMap(XinghuoSnapshot.SampleScale.init(rawValue:)) ?? .medium, around: origin)
        }
    }
}
