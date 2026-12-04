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
        if let status, status.isTerminal { _ = terminatedOrders.admits(orderID: orderID, status: status) }
        if status == .completed, let following = activeOrderID, following != orderID {
            // 协调器正跟着另一单在跑：A 单跑完的消息迟到，不许拆掉 B 单的会话和跑步卡。
            // A 的里程早已随换单清掉，这里也换不出带里程的绿卡，只注销 A。
            ClientFlowDiagnostics.record(event: "completed-other-order-kept-session", operation: "escort-session")
        } else if status == .completed {
            updateOwnedOrder(orderID: orderID, status: .completed)
        } else {
            clearOwnedOrder()
        }
    }
}

extension LiveEscortSessionCoordinator {
    /// 首页刷新发现手上那一单从 `/api/orders/active` 或派单摘要里消失了，不知道它是怎么结束的（#1081 同类）。
    ///
    /// 例如 App 在后台、WebSocket 断着时跑完，首页轮询先于推送发现单子没了。原来直接 `clearOwnedOrder()`，
    /// 跑步卡被收掉、里程清空，再也换不出「跑完了」绿卡。
    /// 现在只在协调器正跟着这一单跑（`.inProgress`）时先问一次详情：是 `COMPLETED` 就换绿卡，
    /// 其余状态、取不到或超时都照原样收会话。其余情况（没在跑、跟的是别的单）与原来一样立即 `clearOwnedOrder()`。
    /// 等详情期间推送或订单页已经收掉这一单、或已换成别的单（`activeOrderID` 变了）时什么也不做。
    func releaseVanishedOrder(_ orderID: Int64?, orders: any OrderServing) {
        guard let orderID, activeOrderID == orderID, activeStatus == .inProgress else {
            clearOwnedOrder()
            return
        }
        Task { [weak self] in
            let detail = try? await HomeLoadCoordinator.run(
                timeout: HomeLoadPolicy.defaultTimeout,
                operationName: "vanished-order-detail"
            ) {
                try await orders.orderDetail(orderId: orderID)
            }
            guard let self, self.activeOrderID == orderID else { return }
            ClientFlowDiagnostics.record(event: "vanished-\(detail?.status.rawValue ?? "unresolved")", operation: "escort-session")
            self.releaseOwnedOrder(orderID, status: detail?.status)
        }
    }
}

/// 到过终态（`isTerminal`）的单。订单状态机里终态不会再变回活跃态、订单号全局唯一，所以整个进程里只增不减。
///
/// 拦的是终态之后迟到的旧回包：订单页的详情请求发在跑完前、回来在跑完后，内容是 `IN_PROGRESS`。
/// `OrderStatusReconciler` 在终态时已删掉这一单的记录，拦不住它；不拦的话 `updateOwnedOrder` 会把
/// 收掉的会话和跑步卡重新打开，而轮询已停，没有东西再纠正。
struct TerminatedOrderLedger {
    private var orderIDs: Set<Int64> = []

    /// 这次状态能不能交给协调器。终态顺便记下来。
    mutating func admits(orderID: Int64, status: RunOrderStatus) -> Bool {
        if status.isTerminal {
            orderIDs.insert(orderID)
            return true
        }
        guard !orderIDs.contains(orderID) else {
            ClientFlowDiagnostics.record(event: "stale-after-terminal", operation: "escort-session")
            return false
        }
        return true
    }
}
