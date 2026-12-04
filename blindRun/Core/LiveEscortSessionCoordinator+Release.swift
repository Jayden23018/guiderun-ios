import Foundation

extension LiveEscortSessionCoordinator {
    /// 页面手上的这一单离开了活跃态：注销推送登记，再收会话。
    ///
    /// 跑完（`status == .completed`）走 `updateOwnedOrder`：它在收会话之前把跑步卡换成「跑完了」并保留里程。
    /// 直接 `clearOwnedOrder()` 会先收掉跑步卡、清空里程（#1081）。手上没有可靠新状态时（失联转走、结束等待、
    /// 自己取消）传 `nil`，等于原来的 `clearOwnedOrder()`。
    /// 订单页 `apply` 已经把新状态交过 `updateOwnedOrder`，终态时不走这里（会多一次登记和换绿卡请求）。
    func releaseOwnedOrder(_ orderID: Int64, status: RunOrderStatus?) {
        realtimeCoordinator.unregisterActiveOrder(orderID)
        if status == .completed {
            updateOwnedOrder(orderID: orderID, status: .completed)
        } else {
            clearOwnedOrder()
        }
    }
}
