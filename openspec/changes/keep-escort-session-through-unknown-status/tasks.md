## 1. 实现

- [x] 1.1 新增纯判定 `LiveEscortStatusMemory`（上一个已知状态、`.unknown` 起始时刻、`plannedEnd`，上限两档取早的）
- [x] 1.2 协调器 `isSessionEligible` 改读它；会话内判「跑步中」改读会话状态；上报循环发现到上限时交给 reconcile 拆会话
- [x] 1.3 `updateOwnedOrder` 多收 `plannedEnd`，8 处调用点照传（跑完直接报 `.completed` 那一处不需要）
- [x] 1.4 `.unknown` 时记诊断事件 `unknown-status-kept` / `unknown-status-not-started`，只含事件名
- [x] 1.5 改 `RunOrderStatus+LiveEscort.swift` 里过时的「待拍板」注释

## 2. 验证

- [x] 2.1 单测 `LiveEscortUnknownStatusTests`（13 条）已写，未执行
- [x] 2.2 编译门禁 `build-for-testing` 通过；SwiftLint 棘轮没有新增违规
- [x] 2.3 真机跑 `LiveEscortUnknownStatusTests` 与 `EscortBackgroundLocationTests`、`RunRecordTests`、`LiveEscortTrackTests`（负责人统一真机验收）
  - 2026-11-30 真机六批单测共 503 passed、0 failed，#1062 F 组「单测」行已勾（`LiveEscortUnknownStatusTests` 13 条、另含 `EscortPreciseLocationGateTests`）
- [ ] 2.4 真机两台手机陪跑中注入一个不认识的状态，确认两端位置互推不断、到上限后停（负责人统一真机验收）
