## MODIFIED Requirements

### Requirement: 举报与拉黑入口只凭后端下发的对方 id 显示

入口 MUST 只在后端下发了对方 id 时显示。订单详情与记录详情取 `counterpartUserId`，通话页取通话端点的 `counterpartUserId`，固定搭档页取原有的 id 字段；跑者订单页的「举报」与陪跑员离开过的单取 `GET /api/orders/{id}/reportable-counterparts` 列出的 `userId`。客户端 MUST NOT 猜测或拼凑 id，MUST NOT 用这个字段判断别的事，也 MUST NOT 为它加提示。

#### Scenario: 字段为空时不显示入口
- **WHEN** 订单详情的 `counterpartUserId` 为空
- **THEN** 这一页不出现「不再匹配此人」；「举报」按这一单上能举报的人判

#### Scenario: 字段类型不对时订单照常显示
- **WHEN** 后端把 `counterpartUserId` 下发成非数字
- **THEN** 订单解码成功，这个字段按空处理

#### Scenario: 跑步中页不放入口
- **WHEN** 订单状态是 `IN_PROGRESS`
- **THEN** 跑步中页不出现这两个入口，这一屏的安全动作仍只有求助

## ADDED Requirements

### Requirement: 按这一单上能举报的人举报

跑者订单页（通话那两屏、跑步中、跑完那一幕除外）的「举报」与陪跑员离开过的单的「举报跑者」SHALL 用 `GET /api/orders/{id}/reportable-counterparts`。只有一位时 SHALL 直接进举报页；多于一位时 SHALL 先让用户选，每项读作掩码姓名（去星号）加关系。选中后 SHALL 照旧 `POST /api/reports`，`targetUserId` 是选中的 `userId`，`orderId` 是这一单。`relation` 是开放枚举，不认识的值 SHALL 显示为「这一单上和你有过交集的人」。

#### Scenario: 一位直接进举报页
- **WHEN** 列表只有一位
- **THEN** 点「举报」直接打开举报页，举报对象是这一位

#### Scenario: 几位先选
- **WHEN** 列表有现任陪跑员和一位接单后离开的陪跑员
- **THEN** 先列出两位让用户选，读屏念「张，接单后离开」这类

#### Scenario: 没有可举报的人
- **WHEN** 进页面时取到空列表，或 403 / 404
- **THEN** 不显示举报入口

#### Scenario: 取失败
- **WHEN** 进页面或点了之后请求失败
- **THEN** 入口留着；点了之后弹层打开，说「没拉到可以举报的人。」加上按错误分类的原因（只有手机确实没网才说检查网络），并给重试，同时念出来

#### Scenario: 会话失效
- **WHEN** 请求返回 401，会话失效
- **THEN** 不念「没拉到」，收起弹层，交给全局的会话失效处理

#### Scenario: 请求被取消或过期
- **WHEN** 预取被取消（订单状态变了、页面关了），或较早发出的请求在较新的之后才回来
- **THEN** 不算失败，也不覆盖较新的结果
