## 1. 协调器

- [x] 1.1 `releaseVanishedOrder(_:orders:)`，两端首页加载路径改调它
- [x] 1.2 `updateOwnedOrder` 忽略终态后的非终态；`releaseOwnedOrder` 带终态时也记下
- [x] 1.3 `releaseOwnedOrder(_, .completed)` 在协调器跟着另一单时不拆会话
- [x] 1.4 单测 `LiveEscortLateUpdateTests`（7 条，含复核后改的两条）

## 2. 验证

- [x] 2.1 `build-for-testing` 编译门禁通过
- [ ] 2.2 真机跑 `LiveEscortLateUpdateTests`、`LiveEscortReleaseOwnedOrderTests`、`VolunteerCompletedLiveActivityTests`（负责人 11-05 定不跑测试，由负责人自己验）
