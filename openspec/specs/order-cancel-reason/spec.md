# order-cancel-reason Specification

## Purpose
规定跑者与陪跑员取消订单时的两步确认层：怎样选择本角色的预设原因、原因怎样随 `POST /api/orders/{id}/cancel` 发给后端，以及界面上怎样告诉用户对方会看到这个原因。
## Requirements
### Requirement: 取消分两步，第二步选原因
取消订单的确认层 SHALL 分两步：第一步确认要不要取消，默认动作是保留；按「仍然取消」后进入第二步，列出当前角色的 5 个预设原因和一行「不说原因，直接取消」。第二步有「上一步」回到第一步，不发取消请求。确认层 SHALL NOT 使用红色。

#### Scenario: 点原因即取消
- **WHEN** 跑者在第二步点「身体不舒服」
- **THEN** App 发 `POST /api/orders/{id}/cancel`，请求体为 `{"reason":"BLIND_UNWELL"}`

#### Scenario: 不说原因
- **WHEN** 用户在第二步点「不说原因，直接取消」
- **THEN** App 发取消请求且不带请求体，行为与加原因之前相同

#### Scenario: 回到上一步
- **WHEN** 用户在第二步点「上一步」
- **THEN** 回到第一步，不发任何请求

### Requirement: 只列本角色的原因
跑者 SHALL 只看到 `BLIND_` 开头的 5 个原因，陪跑员 SHALL 只看到 `VOLUNTEER_` 开头的 5 个原因，显示名用契约里的中文名。

#### Scenario: 陪跑员看到的原因
- **WHEN** 陪跑员进入第二步
- **THEN** 列出「时间冲突了 / 身体不舒服 / 天气不合适 / 路上耽搁，赶不过去 / 其他」

### Requirement: 告知对方会看到原因，但不宣称已送达
第二步 SHALL 写明对方收到的取消通知里会带上所选原因。取消成功后 App SHALL NOT 说「已告诉对方」之类宣称送达的话。

#### Scenario: 说明文字
- **WHEN** 跑者进入第二步
- **THEN** 屏幕上写明陪跑员收到的取消通知里会带上这句

### Requirement: 跑者匹配规则说明不丢
跑者第一步在 `PENDING_MATCH` / `REMATCHING` 时 SHALL 保留「匹配规则说明」入口，排在取消动作之后。

#### Scenario: 匹配中取消
- **WHEN** 订单是 `PENDING_MATCH`，跑者打开取消确认
- **THEN** 第一步里有「匹配规则说明」

