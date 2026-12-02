## Why

后端 #915 新增 `GET /api/orders/{orderId}/reportable-counterparts`（交接 backend#1088）。现在订单页的「举报」只认 `counterpartUserId`，它只指现在这一位陪跑员：接单后离开的陪跑员，跑者举报不到；陪跑员离开一单后订单详情是 403，他举报不到跑者。

## What Changes

- 新增端点、模型（`relation` 开放枚举）、`SafetyServing.reportableCounterparts(orderId:)` 与 Mock。
- 跑者订单页（含已取消、暂无陪跑员的单）「···」里的「举报」改按这一单上能举报的人走：一位直接进举报页，几位先选人。通话那两屏、跑步中、跑完那一幕不变。「不再匹配此人」仍只对现在这一位。
- 陪跑员离开结果页（`/departure` 页与取消后的结果页是同一页）加「举报跑者」；离开过的订单列表每行加左滑与读屏操作「举报跑者」。
- 进页面先取一次：空列表或 403 / 404 时入口隐藏，取失败时入口留着；点了之后弹层一定打开，取不到就在弹层里说清楚并给重试。

## Capabilities

### New Capabilities

### Modified Capabilities
- `user-report-and-block`: 入口的对方 id 多一个来源；新增按「这一单上能举报的人」举报的要求。

## Impact

- 端点：新增调用 `GET /api/orders/{id}/reportable-counterparts`；`POST /api/reports` 不变。
- 代码：`OrderEndpoint`、`UserSafetyModels`、`SafetyService`、Mock、新文件 `Shared/ReportableCounterparts.swift`、`BlindOrderStatusView(+Stage)`、`VolunteerDepartureView`、`VolunteerDeparturesView`；生成器 filter 加这条路径并重新生成 `Packages/AidRunAPI`。
- 测试：`ReportableCounterpartsTests`、`OrderEndpointTests`。只编译，真机用例由负责人跑。
