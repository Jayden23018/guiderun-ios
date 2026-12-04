# 「放下这一单」收进陪跑会话协调器（#1081 后续）

## Why
订单离开活跃态时，各页面自己成对调 `realtimeCoordinator.unregisterActiveOrder` 和 `liveEscortCoordinator.clearOwnedOrder()`。
「跑完要走 `updateOwnedOrder(.completed)`，不走 `clearOwnedOrder()`」这条规则因此在三处各写一遍，陪跑员首页漏了，
导致锁屏「跑完了」绿卡没有里程或不出现（#1081，真机单测已证实）。把规则收进协调器的一个入口，以后新加的调用点不会再漏。

## What Changes
- `LiveEscortSessionCoordinator` 加 `releaseOwnedOrder(_:status:)`：注销推送登记；`status == .completed` 时走换绿卡那条路，其余收会话。
- 盲人首页（实时推送、首页取消）、陪跑员首页（实时推送、失联转走）、陪跑员订单页（自己取消 / 被转走、结束等待）改调这个入口，删掉成对调用。
- 不动：两端订单页在 `updateOwnedOrder` 之后那段终态处理、两端首页的加载路径、锁屏「约跑进度」卡与陪跑员出发卡的同步、所有调用顺序。

## Capabilities

### New Capabilities
- `owned-order-release`: 订单离开活跃态时，陪跑会话与锁屏跑步卡怎么收尾。

### Modified Capabilities
（无）

## Impact
- 代码：`blindRun/Core/LiveEscortSessionCoordinator.swift`、`blindRun/BlindRunner/BlindRunnerHomeView.swift`、`blindRun/Volunteer/VolunteerHomeViewModel+Loading.swift`、`blindRun/Volunteer/VolunteerInServiceViewModel+OrderUpdates.swift`、`blindRun/Volunteer/VolunteerInServiceViewModel+Nudges.swift`。
- 不涉及接口契约与后端。
