# 跑完前后消息乱序时的会话收尾（#1081 同类的三处遗留）

## Why
#1083/#1084 把「订单离开活跃态」收进 `LiveEscortSessionCoordinator.releaseOwnedOrder`，复盘时又查到三处同类问题，都会让锁屏跑步卡和陪跑会话收错：
1. 两端首页刷新时发现手上那一单从 `/api/orders/active`（盲人）或派单摘要（陪跑员）里消失，直接 `clearOwnedOrder()`。App 在后台、推送断着时跑完，就换不出带里程的「跑完了」绿卡。
2. 跑完之后，跑完前发出的订单详情请求迟到，回包是 `IN_PROGRESS`。`OrderStatusReconciler` 已在终态时删掉这一单的记录，迟到回包一路放行到 `updateOwnedOrder(.inProgress)`，把收掉的会话和跑步卡重新打开，之后轮询已停，没有东西纠正。
3. 协调器正跟着 B 单在跑时，A 单 `COMPLETED` 的消息迟到，`releaseOwnedOrder(A, .completed)` 换单时拆掉了 B 的会话和跑步卡，A 也换不出绿卡。

## What Changes
- 协调器加 `releaseVanishedOrder(_:orders:)`：只在正跟着这一单跑（`.inProgress`）时先问一次详情（`GET /api/orders/{id}`，限时 `HomeLoadPolicy.defaultTimeout`），`COMPLETED` 就换绿卡，其余、取不到、超时照原样收会话；没在跑或跟的不是这一单时立即 `clearOwnedOrder()`，与原来一样。等详情期间这一单已被别处收掉或换了单，就什么也不做。两端首页加载路径改调它。
- `updateOwnedOrder`：到过终态（`isTerminal`）的单，再来非终态一律忽略；经 `releaseOwnedOrder` 带终态收尾的也记下。订单号全局唯一，整个进程里只增不减。
- `releaseOwnedOrder(_, .completed)`：协调器正跟着另一单时只注销这一单，不动正在跑的会话。
- 不动：取消、转走、结束等待等其余收尾路径；订单页的终态处理；锁屏「约跑进度」卡。

## Capabilities

### Modified Capabilities
- `owned-order-release`: 加三条乱序场景下的要求。

## Impact
- 代码：`blindRun/Core/LiveEscortSessionCoordinator.swift`、`blindRun/Core/LiveEscortSessionCoordinator+Release.swift`、`blindRun/BlindRunner/BlindRunnerHomeView.swift`、`blindRun/Volunteer/VolunteerHomeViewModel+DispatchSummary.swift`。
- 契约：只用已有的 `GET /api/orders/{id}`。陪跑员对已完成订单能否读详情 spec 没写；读不到（403）时退回原行为，不影响其余流程。
