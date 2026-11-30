## Why

后端已上线两项能力，iOS 只差界面（#1035）：取消订单时可以附一个预设原因（backend#1055），陪跑员离开一单后可以读到自己是怎么离开的（backend#1047）。现在陪跑员被系统换掉后，订单页拿到 403 就静默关掉，他不知道发生了什么；跑者和陪跑员取消时也没法告诉对方原因。

## What Changes

- 两端取消订单改成两步底部弹层：第一步确认要不要取消（默认是保留），第二步列出本角色的 5 个预设原因，点一行就带这个原因取消，最下面一行不带原因取消。
- 跑者端取消确认从系统对话框换成上述弹层；「匹配规则说明」链接仍只在匹配中 / 重新匹配中出现。
- 陪跑员订单页开着时被系统换掉（含冷启动时详情 403），不再静默关页，改成原地显示离开结果页。自己按的取消仍是念一句再关页。
- 新增「离开过的订单」列表页，入口在陪跑员首页「最近陪跑」下面，只在有记录时出现。
- 设计稿：`docs/ui/mockups/cancel-reason-and-departure-20261201/`（负责人 2026-12-01 授权按推荐定 A + E1）。

## Capabilities

### New Capabilities
- `order-cancel-reason`: 取消订单时选预设原因的交互与请求体。
- `volunteer-departure-record`: 陪跑员离开结果页、离开过的订单列表与入口。

### Modified Capabilities

## Impact

- 端点：`POST /api/orders/{id}/cancel` 带可选请求体（服务层已接）；新增调用 `GET /api/orders/{id}/departure`、`GET /api/orders/departures`。
- 代码：`OrderService` / `OrderEndpoint` / Mock、`BlindOrderStatusView`、`VolunteerCancelSheet`、`VolunteerInServiceView(Model)`、陪跑员首页。
- 测试：取消弹层相关 UI 用例的按钮名会变；只编译，真机用例由负责人跑。
