# 接单前的派单邀请只显示起点大致区域（backend#1106，#901 F-14）

## Why
派单邀请会发给同批每个候选人，拒单、过期、没轮到的人也收得到。负责人 2026-12-01 定：接单前只给起点的区县加街道，不给精确地址和坐标（隐私红线：`AGENTS.md` §8，接单前隐藏盲人的位置类信息）。后端 PR #1105 已合并，三处下发口径（WS `NEW_ORDER`、`GET /api/volunteer/pending-invites`、`GET /api/orders/available`）都变了：

- 新增 `startArea`：区县加街道，如「南山区粤海街道」；`null` 表示没算出来。
- `startAddress` 与 `startArea` 相同；没算出来时是固定文字「具体地点接单后可见」，不是 null。仅为旧客户端兼容而保留。
- `startLatitude` / `startLongitude` 恒为 `null`（键仍在）。
- `distanceKm` 是发邀请那一刻存下的粗档位（0.5 公里一档，向上取整，最小 0.5），不随志愿者移动变化。WS 位置未知时给 0，待回复列表位置未知时给 `null`。

现在 App 邀请卡、邀请横幅、订单页邀请态副标题、通话页眉、锁屏实时活动都读 `startAddress`，会把「具体地点接单后可见」当地点显示；距离 0 会被显示成「离你 0 公里」，误导陪跑员。

## What Changes
- `WSNewOrder` 新增 `startArea`，加两个展示用判定：`startAreaText`（空白当没有）和 `distanceToStartKm`（`nil` 与 `<= 0` 都当「不知道」，不显示）。
- 邀请卡待回复态与已接下态、邀请横幅副标题、订单页邀请态副标题、锁屏实时活动的集合点、通话页眉：起点改读 `startAreaText`，为空就隐藏这一行。邀请态不再读 `startAddress`。
- 邀请卡的「离你」格、订单页邀请态的距离、通话页眉的距离：改读 `distanceToStartKm`。
- 解码本来就容忍 `startLatitude` / `startLongitude` 为 `null`，邀请侧没有任何地方用它们画地图或算距离；加单测钉住。
- Mock、UI 测试种子、Preview 的派单数据改成后端真实形状：`startArea` 有值、`startLatitude` / `startLongitude` 为 `nil`、`startAddress` 与 `startArea` 相同。
- 不动：接单后 `GET /api/orders/{id}`、通话磨合页 `GET /api/orders/{id}/intro-call` 的精确地址与坐标，以及所有读它们的页面。
- 不动：`AvailableOrderResponse` 不加 `startArea`。App 只用它给邀请卡补视力、牵引方式和时长（见该类型注释），没有「可接单列表」界面，多解一个没人渲染的字段违背「只解本轮要用的」。

## Capabilities

### New Capabilities
- `dispatch-invite-start-area`: 接单前的派单邀请显示起点大致区域与粗档距离，不用精确地址和坐标。

## Impact
- 代码：`blindRun/Core/Models/DispatchInviteModels.swift`、`blindRun/Volunteer/VolunteerInviteSheet.swift`、`VolunteerOrderFlowStep.swift`、`VolunteerOrderMetric.swift`、`VolunteerIntroCallView.swift`、`VolunteerHomeViewModel+Dispatch.swift`，以及 Mock、种子、Preview 数据。
- 契约：后端 origin/main 的 `docs/api_spec.yaml`（`PendingInviteItem`、`AvailableOrderResponse`）与 `docs/websocket-protocol.md` 的 `NEW_ORDER` 一节。契约里 `pending-invites` 的接口说明写「`distanceKm` 用当前位置算」，与同文件 `PendingInviteItem.distanceKm` 字段说明（发邀请时存下的值）不一致，iOS 按字段说明；已在 backend#1106 下提出。
- 隐私：邀请侧不再有精确起点；不引入新的数据收集。
