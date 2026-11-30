## Context

服务层已有 `OrderServing.cancel(orderId:reason:)` 与 `OrderCancelReason`（#1034）。陪跑员取消确认已是底部弹层 `VolunteerCancelSheet`（订单页与首页预约卡两处共用）；跑者端是 `BlindOrderStatusView` 上的 `confirmationDialog`。陪跑员订单页在 403 或系统转走时置 `didLoseOrder`，视图据此关页。通知点开目前不导航到订单页，所以本次没有「点通知进结果页」这条路。

## Goals / Non-Goals

**Goals:** 两端取消两步弹层共用一个原因步组件；陪跑员离开结果页、列表、首页入口。

**Non-Goals:** 不做通知点开导航；不改取消的状态判定（`canBlindRunnerCancel`、`BlindArrivalCancelGate` 照旧）；不画最大字号专门布局（陪跑员端不测 AX5）。

## Decisions

- **原因步做成共享视图 `CancelReasonStep`**（`Shared/`），参数是原因列表、对方称呼、回调。跑者新弹层 `BlindCancelSheet` 与 `VolunteerCancelSheet` 各自持有「第一步 / 第二步」状态。备选：做一个通用弹层合并两端第一步——两端第一步文案与无障碍提示差别大，合并要加一串参数，不划算。
- **回调签名 `onCancelOrder: (OrderCancelReason?) -> Void`**，`nil` = 不说原因。view model 的 `cancel(reason:)` / `releaseScheduledOrder(orderID:reason:)` / `cancelOrder(reason:)` 把它透传给服务层。
- **离开结果在原地显示**：`VolunteerInServiceViewModel` 加 `departure` 与 `loadDeparture()`。视图在 `didLoseOrder` 变 true 时先收起面板，再等 `loadDeparture()`；拿到就留在本页（`body` 优先渲染结果页），拿不到照旧 `dismiss()`。备选：push 一个新页——订单页已藏系统导航栏，再推一层会多一个返回目标，不如原地换。
- **竖线复用订单页终态的样子**：`VolunteerOrderFlowStep` 四步，`statusAtDeparture.volunteerOrderFlowStep` 决定停在哪步；`nil`（认不出 / 匹配态）不画。
- **列表与入口共用 `VolunteerDeparturesModel`**：首页只拉 `size=1` 判断有没有；列表页自己一份做分页。
- **Mock**：陪跑员取消时记一条 `VOLUNTEER_CANCELLED` 离开记录，两条 GET 路由回放它，UI 用例不依赖真实后端。

## Risks / Trade-offs

- [UI 用例按旧按钮名找取消] → 改用例：跑者端从「确认取消」改成「仍然取消」再点「不说原因，直接取消」；陪跑员端多点一步。
- [系统转走后结果页请求慢] → 设超时沿用 view model 现有加载超时；失败就关页，行为不比现在差。
- [首页多一次请求] → 只请求一次 `size=1`，失败静默不显示。
