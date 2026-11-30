import Foundation

// MARK: - 陪跑员离开过的单（后端 #1045）

extension MockAPIClient {
    /// 两条离开记录路由。拆在主路由外面：主路由函数与文件长度有 SwiftLint 棘轮。
    /// `/confirm-departure` 的后缀是 `-departure`，不会撞上 `/departure`。
    func routeDepartures(method: HTTPMethod, path: String, query: [String: String]?) throws -> Any? {
        guard method == .get else { return nil }
        if path == "/api/orders/departures" { return handleGetDepartures(query: query) }
        if path.hasSuffix("/departure"), let orderId = extractOrderId(from: path) {
            return try handleGetDeparture(orderId: orderId)
        }
        return nil
    }

    /// `GET /api/orders/{id}/departure`：多次离开取最近一次；没有记录回 403，与契约一致。
    func handleGetDeparture(orderId: Int64) throws -> VolunteerDepartureResponse {
        guard let departure = volunteerDepartures.first(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_PERMISSION_DENIED", message: "您无权查看此订单"))
        }
        return departure
    }

    /// `GET /api/orders/departures`：按 `page` / `size` 切片，跑者恒为空页。
    func handleGetDepartures(query: [String: String]?) -> PageVolunteerDepartureResponse {
        let records = mockRole == .volunteer ? volunteerDepartures : []
        let page = max(0, Int(query?["page"] ?? "") ?? 0)
        let size = min(100, max(1, Int(query?["size"] ?? "") ?? 10))
        let start = min(records.count, page * size)
        let end = min(records.count, start + size)
        return PageVolunteerDepartureResponse(content: Array(records[start..<end]), last: end >= records.count)
    }
}
