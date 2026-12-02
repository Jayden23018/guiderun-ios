# user-report-and-block Specification

## Purpose
TBD - created by archiving change add-user-report-and-block. Update Purpose after archive.
## Requirements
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

### Requirement: 只有对方写的留言可以举报

留言的「举报」MUST 只给 `fromRole` 不等于当前角色的留言，并在请求里带留言 `id`。`fromRole` 未知时 MUST NOT 显示。

#### Scenario: 自己写的留言
- **WHEN** 陪跑员看自己发的留言
- **THEN** 这条留言旁没有「举报」

#### Scenario: 对方写的留言
- **WHEN** 跑者看陪跑员发的留言，且本单的 `counterpartUserId` 有值
- **THEN** 这条留言旁有「举报」，提交时 `messageId` 是这条留言的 `id`

### Requirement: 举报请求符合后端契约

举报原因 MUST 只取 `HARASSMENT`、`UNSAFE_BEHAVIOR`、`FALSE_INFO`、`OTHER`。补充说明可空，MUST 去掉首尾空白，MUST 按 UTF-16 计数且不超过 1000。没选原因时 MUST NOT 发请求。

#### Scenario: 补充说明超长
- **WHEN** 补充说明超过 1000 个 UTF-16 单元
- **THEN** 不发请求，屏幕显示并朗读原因，已写的字保留

#### Scenario: 提交成功
- **WHEN** 后端返回 201
- **THEN** 页面留在原处显示工单号，并朗读同一句话

### Requirement: 不再匹配此人需要二次确认且对方无感知

点「不再匹配此人」MUST 先弹确认，确认文案 MUST 说清后果与解除位置。App MUST NOT 在对方的任何界面暴露拉黑关系。

#### Scenario: 用户取消
- **WHEN** 用户在确认里选取消
- **THEN** 不发请求

#### Scenario: 确认成功
- **WHEN** 用户确认且后端返回 204
- **THEN** 屏幕显示并朗读结果，这一页不再显示这个入口

### Requirement: 已拉黑的人可以查看和解除

「我的」页 MUST 有「已拉黑的人」列表，列表 MUST 有加载中、空、失败三种状态。解除 MUST 二次确认。列表里解不了码的一项 MUST 被跳过，MUST NOT 让整页失败。

#### Scenario: 解除
- **WHEN** 用户确认解除
- **THEN** 发 `DELETE /api/users/{userId}/block`，重新拉取列表，并朗读结果

### Requirement: 对象不符合条件时不区分原因

举报或拉黑返回 404 `RESOURCE_NOT_FOUND` 时，App MUST 只显示一句通用文案，MUST NOT 区分对方不存在、没有交集或订单对不上。

#### Scenario: 拉黑被拒
- **WHEN** 拉黑返回 404 `RESOURCE_NOT_FOUND`
- **THEN** 屏幕显示并朗读通用文案

### Requirement: 账号停用提示说清现状和出路

`ACCOUNT_SUSPENDED` MUST 朗读后端 message，并补上这是平台限制以及去哪里联系客服。入口名 MUST 与「我的」页上的行同名，即「联系客服」。App MUST NOT 把用户退回登录页。陪跑员派单摘要含这个原因时，首页滑块 MUST NOT 允许滑开。

#### Scenario: 下单被拒
- **WHEN** 下单返回 403 `ACCOUNT_SUSPENDED`
- **THEN** 提示里同时有后端 message 和「联系客服」的位置，登录态不变

#### Scenario: 后端 message 为空
- **WHEN** 同一个错误的 message 为空
- **THEN** 本地文案说清发生了什么、为什么、能做什么、谁能帮

#### Scenario: 派单摘要带未知原因
- **WHEN** `notAvailableReasons` 里有客户端不认识的值
- **THEN** 摘要照常解码，未知值落到 `.unknown`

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

