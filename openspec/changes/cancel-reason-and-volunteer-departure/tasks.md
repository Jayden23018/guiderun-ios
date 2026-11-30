## 1. 契约接入

- [ ] 1.1 新增 `VolunteerDepartureResponse` / 分页模型，`reason` 开放枚举，`statusAtDeparture` 用宽松解码的 `RunOrderStatus`
- [ ] 1.2 `OrderEndpoint` 加 `departure(orderId:)`、`departures`；`OrderServing` 加 `departure(orderId:)`、`departures(page:size:)`，`FakeOrderService` 跟上
- [ ] 1.3 Mock：陪跑员取消时记离开记录，路由两条 GET

## 2. 取消原因

- [ ] 2.1 共享原因步 `CancelReasonStep`
- [ ] 2.2 `VolunteerCancelSheet` 加第二步，回调带原因；订单页与首页预约卡两处透传到 view model
- [ ] 2.3 跑者端新增 `BlindCancelSheet` 取代 `confirmationDialog`，保留匹配规则说明与汇合态文案；`cancelOrder(reason:)`

## 3. 离开结果

- [ ] 3.1 文案与展示口径 `VolunteerDepartureCopy`（含认不出的原因 / 状态）
- [ ] 3.2 离开结果页 `VolunteerDepartureView`
- [ ] 3.3 订单页被系统换掉时读 `/departure` 并原地显示，读不到照旧关页
- [ ] 3.4 列表页 `VolunteerDeparturesView` 与分页模型
- [ ] 3.5 首页「最近陪跑」下面的入口行，只在有记录时出现

## 4. 验证

- [ ] 4.1 补单测：原因列表按角色、离开文案映射、取消请求体
- [ ] 4.2 改受影响的 UI 用例
- [ ] 4.3 `build-for-testing` 编译门禁通过（`CODE_SIGNING_ALLOWED=NO`），规格覆盖校验通过
