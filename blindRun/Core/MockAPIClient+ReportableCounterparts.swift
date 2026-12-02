import Foundation

// MARK: - 这一单上能举报的人（后端 #915，iOS 交接 backend#1088）

extension MockAPIClient {
    /// 演示用的跑者 id。Mock 的订单上没有跑者 id 字段，陪跑员那一侧举报跑者时用它。
    static let mockReportableBlindId: Int64 = 9100
    /// 截图「多人要选」那一屏时多出来的一位较早离开的陪跑员（`AIDRUN_MOCK_REPORTABLE_EXTRA_DEPARTED=1`）。
    static let mockEarlierDepartedVolunteer = ReportableCounterpart(userId: 9006, nameMasked: "赵*", relation: .leftAfterAccepting)

    /// 拆在主路由外面：主路由函数有 SwiftLint 棘轮。
    /// 包成 `SkippingUndecodable`：`SafetyService` 按逐项宽容的类型取，裸数组会在 `request` 的类型转换里变成解码失败。
    func routeReportableCounterparts(method: HTTPMethod, path: String) throws -> Any? {
        guard method == .get, path.hasSuffix("/reportable-counterparts"), let orderId = extractOrderId(from: path) else { return nil }
        return SkippingUndecodable(wrappedValue: try handleGetReportableCounterparts(orderId: orderId))
    }

    /// 照契约：跑者看到订单上的陪跑员**和**接单后离开的陪跑员；陪跑员只有订单上有他或他离开过，才列出跑者，否则 403。
    /// 姓名一律掩码成只留首字（契约 `nameMasked`），种子里的全名不原样下发。
    func handleGetReportableCounterparts(orderId: Int64) throws -> [ReportableCounterpart] {
        guard let order = orders.first(where: { $0.orderId == orderId }) else {
            throw APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "订单不存在"))
        }
        if let preset = reportableCounterpartsByOrder[orderId] { return preset }
        let departed = volunteerDepartures.contains { $0.orderId == orderId }
        switch mockRole {
        case .blind:
            var list: [ReportableCounterpart] = []
            if let id = order.counterpartUserId {
                list.append(ReportableCounterpart(userId: id, nameMasked: Self.masked(order.volunteerName, fallback: "陪跑员"), relation: .orderVolunteer))
            }
            if departed, order.counterpartUserId != Self.mockOrderVolunteerId {
                list.append(ReportableCounterpart(userId: Self.mockOrderVolunteerId, nameMasked: Self.mockOrderVolunteerName, relation: .leftAfterAccepting))
            }
            if ProcessInfo.processInfo.environment["AIDRUN_MOCK_REPORTABLE_EXTRA_DEPARTED"] == "1" {
                list.append(Self.mockEarlierDepartedVolunteer)
            }
            return list
        case .volunteer where departed || order.counterpartUserId != nil:
            return [ReportableCounterpart(userId: Self.mockReportableBlindId, nameMasked: Self.masked(order.blindName, fallback: "跑者"), relation: .orderBlind)]
        default:
            throw APIError.serverError(ErrorResponse(code: "ORDER_PERMISSION_DENIED", message: "您无权查看此订单"))
        }
    }

    /// 「李明」→「李*」；已掩码的「陈*」不变；没名字时用契约的兜底词。
    static func masked(_ name: String?, fallback: String) -> String {
        guard let first = name?.trimmingCharacters(in: .whitespacesAndNewlines).first else { return fallback }
        return "\(first)*"
    }
}
