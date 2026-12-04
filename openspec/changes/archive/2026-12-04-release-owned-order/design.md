## Context
见 proposal.md 的 Why。约束（上一轮架构复盘查到的，改动不许破坏）：

- `updateOwnedOrder` 对同单同状态直接返回（coalesced），不会再登记。
- `updateLiveActivityPartnerName` 必须排在 `updateOwnedOrder` 之后；陪跑员 `requestTrackConsentIfStandbyResumesWithoutIt()` 必须在交给协调器之后（#420）。本变更不碰这两处所在的路径。
- 两端订单页在 `apply` 里先用新状态调 `updateOwnedOrder`，终态时再单独注销登记；这时协调器已经收过会话。

## Goals / Non-Goals

**Goals:**
- 「跑完走换绿卡、其余收会话」只写在协调器一处。
- 每个替换点的副作用序列与替换前相同（同样的注销、同样的会话收尾、同样的锁屏卡调用）。

**Non-Goals:**
- 两端订单页 `apply` 的终态段：它们已经把新状态交过 `updateOwnedOrder`，再走新入口会多一次登记和一次换绿卡请求。保持原样。
- 两端首页的加载路径（`performActiveOrderLoad`、`applyDispatchSummary`）：它们按「上一单 / 这一单」两个号处理，形状不同。`/active` 里那一单消失时会直接 `clearOwnedOrder()`，没有最终状态，换不了绿卡；这是另一个问题，记在 PR 的「看到但没处理」。
- 锁屏「约跑进度」卡（`BlindOrderActivityController`）和陪跑员出发卡（`GuideRunActivityController`）的同步。

## Decisions

### 入口签名 `releaseOwnedOrder(_ orderID: Int64, status: RunOrderStatus?)`
```swift
func releaseOwnedOrder(_ orderID: Int64, status: RunOrderStatus?) {
    realtimeCoordinator.unregisterActiveOrder(orderID)
    if status == .completed {
        updateOwnedOrder(orderID: orderID, status: .completed)
    } else {
        clearOwnedOrder()
    }
}
```
- 先注销、再收会话，与现有盲人首页的顺序相同。
- `status` 可空：失联转走、结束等待、自己取消这几处手上没有可靠的新状态，传 `nil` 等于原来的 `clearOwnedOrder()`。
- 不选「让 `clearOwnedOrder` 自己判是不是跑完」：它没有状态参数，而且 `reset`、换单都走它，改它会波及登出和换 token。

### 替换点（逐个对照副作用）
| 位置 | 原来 | 之后 | 副作用是否相同 |
|---|---|---|---|
| 盲人首页 `applyRealtimeStatus` 非活跃分支 | unregister；completed ? update(.completed) : clear | `release(id, status: updated.status)` | 相同 |
| 盲人首页 `cancelActiveOrder` | unregister；clear | `release(id, status: updated.status)` | 状态不是 `COMPLETED` 时相同。取消后详情回来是 `COMPLETED` 的话改为换绿卡（取消请求恰好撞上跑完，换绿卡才是对的） |
| 陪跑员首页 `leaveActiveOrder` | completed ? (unregister；update(.completed)) : drop | `release(id, status: updated.status)` | 相同 |
| 陪跑员首页 `dropActiveOrder`（失联转走） | unregister；clear | `release(id, status: nil)` | 相同 |
| 陪跑员订单页 `releaseOrder`（取消 / 转走） | unregister；clear；stopPolling | `release(id, status: nil)`；stopPolling | 相同 |
| 陪跑员订单页 `endWaiting` | unregister；clear；结束出发卡 | `release(id, status: nil)`；结束出发卡 | 相同 |

## Risks / Trade-offs
- [替换时漏掉或多出一次注销] → 每处替换前后读一遍，单测覆盖入口本身的两条分支。
- [盲人首页取消撞上跑完时行为变化] → 只在后端把取消请求后的详情返回成 `COMPLETED` 时发生，换绿卡比立即收卡更符合「跑完」的状态；PR 里写明。
