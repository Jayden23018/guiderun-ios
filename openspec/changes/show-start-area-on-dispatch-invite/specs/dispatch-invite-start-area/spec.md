## ADDED Requirements

### Requirement: Dispatch invites show only the approximate start area
接单前的派单邀请（WS `NEW_ORDER` 与 `GET /api/volunteer/pending-invites`）SHALL 用 `startArea` 显示起点。`startArea` 为 `null` 或空白时 SHALL 隐藏起点这一行，不显示 `startAddress`，不显示占位文字。邀请界面 SHALL NOT 使用 `startLatitude`、`startLongitude` 画地图或计算距离。

#### Scenario: Area is present
- **WHEN** 邀请的 `startArea` 是「南山区粤海街道」
- **THEN** 邀请卡、邀请横幅和订单页邀请态副标题显示「南山区粤海街道」，不显示 `startAddress`

#### Scenario: Area is null
- **WHEN** 邀请的 `startArea` 是 `null`，`startAddress` 是「具体地点接单后可见」
- **THEN** 起点这一行不出现，副标题只有时间

#### Scenario: Coordinates are null
- **WHEN** 邀请的 `startLatitude` 与 `startLongitude` 都是 `null`
- **THEN** 邀请照常解码和显示，不画起点地图

### Requirement: Distance shown only when it is known
邀请上的 `distanceKm` 是发邀请那一刻存下的粗档位，最小值 0.5。App SHALL 只在 `distanceKm` 大于 0 时显示「离你 X 公里」。`null`（待回复列表位置未知）与 `0`（WS 位置未知）SHALL 都不显示这一格，不显示「0 公里」。

#### Scenario: Position unknown on the push
- **WHEN** `NEW_ORDER` 推送的 `distanceKm` 是 0
- **THEN** 邀请卡没有「离你」一格，读屏也不念距离

#### Scenario: Position unknown on the pending list
- **WHEN** 待回复列表某一项的 `distanceKm` 是 `null`
- **THEN** 同上

#### Scenario: Coarse distance is present
- **WHEN** `distanceKm` 是 1.5
- **THEN** 显示「离你约 1.5 公里」

### Requirement: Exact address stays behind the accept gate
接单后（`GET /api/orders/{id}`）与成为通话磨合人后（`GET /api/orders/{id}/intro-call`）的精确地址和坐标 SHALL 照旧显示。通话页眉在有磨合详情时 SHALL 优先用它的地址，没有时才用邀请的 `startArea`。

#### Scenario: Intro call detail arrives
- **WHEN** 通话磨合页拿到 intro-call 详情，地址是精确地址
- **THEN** 页眉显示精确地址，不显示邀请里的大致区域
