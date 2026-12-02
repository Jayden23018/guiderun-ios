## 1. 契约接入

- [x] 1.1 `ReportableCounterpart` / `ReportableCounterpartRelation`（开放枚举，不认识的值显示「这一单上和你有过交集的人」）
- [x] 1.2 `OrderEndpoint.reportableCounterparts(orderId:)`；`SafetyServing.reportableCounterparts(orderId:)`，逐项宽容；`FakeSafetyService` 跟上
- [x] 1.3 Mock 路由与判定；生成器 filter 加路径并重新生成

## 2. 举报入口

- [x] 2.1 共享 `ReportableCounterpartsModel` 与举报弹层（一位直接进举报页，几位先选，取不到说明并重试）
- [x] 2.2 跑者订单页「···」的「举报」改走新入口（通话那两屏、跑步中、跑完那一幕不变）
- [x] 2.3 陪跑员离开结果页「举报跑者」
- [x] 2.4 离开过的订单列表每行「举报跑者」（左滑与读屏操作）

## 3. 验证

- [x] 3.1 单测 `ReportableCounterpartsTests`，`OrderEndpointTests` 加一行
- [x] 3.2 build-for-testing 编译通过（真机不在线，测试没执行）
