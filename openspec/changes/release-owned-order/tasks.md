## 1. 协调器入口

- [ ] 1.1 `LiveEscortSessionCoordinator` 加 `releaseOwnedOrder(_:status:)`，按 design.md 的签名
- [ ] 1.2 单测：`COMPLETED` 走换绿卡（`finish-requested:<id>:stats`、会话收掉、登记注销）；`CANCELLED` 与 `nil` 不换绿卡、会话收掉

## 2. 替换调用点

- [ ] 2.1 盲人首页 `applyRealtimeStatus` 非活跃分支
- [ ] 2.2 盲人首页 `cancelActiveOrder`
- [ ] 2.3 陪跑员首页 `leaveActiveOrder` 与 `dropActiveOrder`
- [ ] 2.4 陪跑员订单页 `releaseOrder` 与 `endWaiting`
- [ ] 2.5 全仓再搜一次成对的 `unregisterActiveOrder` + `clearOwnedOrder()`，剩下的只能是 design.md Non-Goals 里列的

## 3. 验证

- [ ] 3.1 `build-for-testing` 编译门禁通过
- [ ] 3.2 真机跑覆盖改动的用例：新单测、`VolunteerCompletedLiveActivityTests`、`VolunteerLostLeavesOrderTests`、盲人首页跑完 / 取消相关用例
