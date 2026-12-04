## ADDED Requirements

### Requirement: A vanished running order is checked before its card is ended
首页刷新发现手上正在跑（`IN_PROGRESS`）的那一单从活跃列表里消失时，App SHALL 先查一次这一单的详情：是 `COMPLETED` 就换「跑完了」绿卡并保留里程，否则收会话。查不到或超时 SHALL 按原样收会话。没在跑的单消失时 SHALL 立即收会话，不查详情。

#### Scenario: Run finished while the app was in the background
- **WHEN** 盲人或陪跑员在跑步中，App 在后台错过 `COMPLETED` 推送，回到前台首页刷新时那一单已不在活跃列表
- **THEN** 详情是 `COMPLETED`，跑步卡换成带里程的「跑完了」

#### Scenario: Session moved on while waiting for the detail
- **WHEN** 详情还没回来，推送已把这一单收掉并接上了下一单
- **THEN** 详情回来后不动下一单的会话

### Requirement: A terminal order does not reopen
一单到过终态（`COMPLETED`、`CANCELLED`、`NO_VOLUNTEER`）后，同一次登录里再收到它的非终态 SHALL 被忽略，不重开陪跑会话和跑步卡。

#### Scenario: Late IN_PROGRESS response after COMPLETED
- **WHEN** 跑完前发出的订单详情请求在 `COMPLETED` 处理之后才回来，内容是 `IN_PROGRESS`
- **THEN** 会话保持收掉，不重新登记、不重开跑步卡

### Requirement: Another order's completion keeps the running session
协调器正跟着另一单时，某一单 `COMPLETED` 的消息 SHALL 只注销那一单的推送登记，不收正在跑的会话和跑步卡。

#### Scenario: Earlier order completes late
- **WHEN** B 单在跑，A 单 `COMPLETED` 的消息迟到
- **THEN** B 单的会话和跑步卡不变
