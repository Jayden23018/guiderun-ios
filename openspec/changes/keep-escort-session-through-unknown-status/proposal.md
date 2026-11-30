# 陪跑中遇到不认识的订单状态时不静默停位置上报（#609）

> 方案由架构师 2026-11-30 经负责人授权代定（负责人 2026-11-30 授权主会话代定方案、按最佳方案修根因）。

## Why

后端给订单状态加了一个客户端还不认识的值时，客户端把它解成 `.unknown`。
旧行为是陪跑会话对 `.unknown` 判「不跑」，于是一单正在陪跑、状态突然变成新值时，
推我方位置、收对方位置、算走散告警三件事一起静默停掉。实时位置是走散告警和求助定位的唯一来源。

## What Changes

- 会话**已经在跑**时遇到 `.unknown`：沿用上一个已知状态的结论，继续跑，按上一个已知状态跑
  （跑步中仍是增强定位、仍记步数、锁屏卡不收）。
- 会话**没在跑**时遇到 `.unknown`（包括这一单第一次收到的就是 `.unknown`）：不启动。
- 沿用有上限：`plannedEnd + 60 分钟`（后端在这一刻自动完成订单）；没有 `plannedEnd` 时从第一次见到
  `.unknown` 起最多 360 分钟（单次最长 300 分钟 + 60 分钟）。两者取早的。到上限就拆会话。
- 原有结束条件照旧：已知的结束态、换单、登出、换身份。
- 遇到 `.unknown` 记一条只含事件名的诊断日志，不带坐标、号码。
- 不加用户可见提示。
- 已知状态的行为不变：仍然只认后端 `status`，不拿 `plannedEnd` 和本机时间比。

## Capabilities

### New Capabilities

（无）

### Modified Capabilities

- `live-escort-location-and-track-summary`：新增一条要求，规定 `.unknown` 下陪跑会话的去留与上限。

## Impact

- 代码：`blindRun/Core/LiveEscortStatusMemory.swift`（新增，纯判定）、`blindRun/Core/LiveEscortSessionCoordinator.swift`、
  `blindRun/Core/Models/RunOrderStatus+LiveEscort.swift`（只改注释），以及 8 处 `updateOwnedOrder` 调用点（多传 `plannedEnd`）。
- 契约：不改。用的是已有的 `OrderDetailResponse.plannedEnd`。
- 隐私：`.unknown` 期间多报的位置只到我们自己的后端，转不转给对方由后端 `sharesLiveLocation()` 决定；有时间上限。
- 后端：不需要改。
