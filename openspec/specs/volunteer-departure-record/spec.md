# volunteer-departure-record Specification

## Purpose
规定陪跑员离开一单（自己取消或被系统换掉）之后，App 怎样告诉他离开原因与订单去向，以及在哪里查看历次离开记录。
## Requirements
### Requirement: 被系统换掉时原地显示离开结果
陪跑员订单页开着时，这一单不再归他（系统转走、详情返回 403 `ORDER_PERMISSION_DENIED`），且不是他在本页自己按的取消，App SHALL 读 `GET /api/orders/{id}/departure` 并在原地显示离开结果页；读不到时 SHALL 按原来的方式回到上一页。

#### Scenario: 没点出发被转走
- **WHEN** 订单页开着，订单因 `DEPARTURE_STALLED` 被转给别人
- **THEN** 页面换成离开结果页，标题是「过了开跑时间还没出发」

#### Scenario: 自己取消
- **WHEN** 陪跑员在订单页自己取消成功
- **THEN** 仍是念一句后关页，不显示离开结果页

#### Scenario: 离开记录读取失败
- **WHEN** `/departure` 请求失败
- **THEN** 关页回到上一页，和改动之前一样

### Requirement: 离开结果页的内容只来自后端快照
离开结果页 SHALL 显示：离开原因（按设计稿文案表）、原定开跑时间（为空时写「这一单」）、订单去向（`orderClosed`）、离开时间，以及停在 `statusAtDeparture` 那一步的竖线。认不出的原因 SHALL 退回「你已不是这一单的陪跑员」；认不出的状态 SHALL 不画竖线。页面 SHALL NOT 显示跑者姓名、地点或是否记临时取消。

#### Scenario: 订单同时结束
- **WHEN** `orderClosed` 为 true
- **THEN** 写「这一单已经结束，不用你再陪跑了。」，不说原因（`true` = 订单当场结束：重派次数用完，或不够一轮通话转为没找到陪跑员）

#### Scenario: 后端加了新原因
- **WHEN** `reason` 是 App 不认识的值
- **THEN** 标题为「你已不是这一单的陪跑员」，页面不报错

### Requirement: 离开过的订单列表
App SHALL 提供「离开过的订单」列表，读 `GET /api/orders/departures`，每页 10 条，滑到底加载下一页；点一行显示该行的离开结果页，不再请求。列表 SHALL 有空态与失败重试。

#### Scenario: 分页
- **WHEN** 第一页 `last` 为 false，用户滑到列表底部
- **THEN** App 请求 `page=1` 并把结果接在后面

### Requirement: 入口只在有记录时出现
陪跑员首页「最近陪跑」下面 SHALL 有一行「离开过的订单」，只在 `/api/orders/departures` 第一页非空时出现。

#### Scenario: 没离开过
- **WHEN** 列表为空或请求失败
- **THEN** 首页不显示这一行

