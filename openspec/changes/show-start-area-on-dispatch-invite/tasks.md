## 1. 模型

- [ ] 1.1 `WSNewOrder` 加 `startArea`、`startAreaText`、`distanceToStartKm`
- [ ] 1.2 单测：解码 `startLatitude` / `startLongitude` 为 `null`；`startArea` 为 `null` 或空白；距离 0 与 `null`

## 2. 界面

- [ ] 2.1 邀请卡（待回复、已接下）、邀请横幅、订单页邀请态副标题改读 `startAreaText`
- [ ] 2.2 「离你」格与订单页距离改读 `distanceToStartKm`
- [ ] 2.3 通话页眉：磨合详情地址优先，其次 `startAreaText`；距离读 `distanceToStartKm`
- [ ] 2.4 锁屏实时活动的集合点读 `startAreaText`

## 3. 数据与验证

- [ ] 3.1 Mock、UI 测试种子、Preview 派单数据改成后端真实形状
- [ ] 3.2 `build-for-testing` 编译门禁通过
- [ ] 3.3 真机跑改动覆盖的单测类，`passed=N failed=0` 且 N>0
