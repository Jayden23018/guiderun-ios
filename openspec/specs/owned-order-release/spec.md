# owned-order-release Specification

## Purpose
订单离开活跃态时，App 收掉陪跑会话（位置互推、后台定位、运动记录）和锁屏跑步卡的规则。跑完的单换成「跑完了」绿卡并保留里程，其余情况立即收掉跑步卡。
## Requirements
### Requirement: Completed orders finish the run card with mileage
订单进入 `COMPLETED` 时，App SHALL 先把这一单的锁屏跑步卡换成「跑完了」（带当时已有的里程），再收陪跑会话。
同一条状态推送被首页和订单页各处理一次时，结果 SHALL 与只处理一次相同，与谁先处理无关。

#### Scenario: Home and order page both receive COMPLETED
- **WHEN** 陪跑员首页和订单页都开着，跑步中收到 `IN_PROGRESS → COMPLETED` 推送
- **THEN** 第一次换绿卡时手上有里程，且换绿卡之前跑步卡没有被收掉

#### Scenario: Only the home receives COMPLETED
- **WHEN** 只有首页开着（盲人端或陪跑员端），收到 `COMPLETED`
- **THEN** 跑步卡换成「跑完了」，陪跑会话收掉，这一单的推送登记注销

### Requirement: Other exits end the session immediately
订单因取消、被转走、结束等待、失联等原因离开活跃态时，App SHALL 注销这一单的推送登记、收掉陪跑会话、立即结束跑步卡，不换「跑完了」。

#### Scenario: Cancelled while running
- **WHEN** 首页收到 `IN_PROGRESS → CANCELLED`
- **THEN** 不换「跑完了」，陪跑会话收掉

### Requirement: A finished card is finished once
已经换成「跑完了」的卡 SHALL NOT 再被换第二次。

#### Scenario: Second finish request for the same order
- **WHEN** 同一单已换过「跑完了」，紧接着又来一次换绿卡请求（里程已清空）
- **THEN** 第二次请求不改这张卡

