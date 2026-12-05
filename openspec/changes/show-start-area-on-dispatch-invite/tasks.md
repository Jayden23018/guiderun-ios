## 1. 模型

- [x] 1.1 `WSNewOrder` 加 `startArea`、`startAreaText`、`distanceToStartKm`
- [x] 1.2 单测：解码 `startLatitude` / `startLongitude` 为 `null`；`startArea` 为 `null` 或空白；距离 0 与 `null`

## 2. 界面

- [x] 2.1 邀请卡（待回复、已接下）、邀请横幅、订单页邀请态副标题改读 `startAreaText`
- [x] 2.2 「离你」格与订单页距离改读 `distanceToStartKm`
- [x] 2.3 通话页眉：磨合详情地址优先，其次 `startAreaText`；距离读 `distanceToStartKm`
- [x] 2.4 锁屏实时活动的集合点读 `startAreaText`

## 3. 数据与验证

- [x] 3.1 Mock、UI 测试种子、Preview 派单数据改成后端真实形状
- [x] 3.2 `build-for-testing` 编译门禁通过
- [x] 3.3 真机跑单测 `InviteStartAreaTests` 等四个类，passed=32 failed=0
- [ ] 3.4 真机 UI 用例 `testMockVolunteerInviteSheetExposesItsThreeActions`（种子距离改为 3.5）：手机走 Wi-Fi，runner 报 code 74 起不来，需 USB 连接后补跑
