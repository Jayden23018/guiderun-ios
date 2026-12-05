## 1. 实现

- [x] 1.1 `FavoriteAddressService`（GET / POST / DELETE）与请求、响应模型；`AppState.favoriteAddresses`
- [x] 1.2 `FavoritePlaceStore` 接上后端：云端 id 对照表、按账号的迁移标记、拉取与迁移、先云端后缓存的增删、单写闸、拉取与写交错时丢弃旧结果
- [x] 1.3 满 10 个不再挤掉最旧的一条，改念「先删一个」
- [x] 1.4 新错误码 `FAVORITE_ADDRESS_LIMIT_EXCEEDED` 接进 `ErrorCode` 与朗读文案；Mock 镜像三个端点和到顶、404
- [x] 1.5 三个路由外壳改成异步写，失败时朗读并弹出提示；首页 `onAppear` 接上、`.task` 拉取
- [x] 1.6 登出清掉对照表与迁移标记
- [x] 1.7 换账号不串数据（安全审查 Important 1、2）：缓存记归属账号，换号先清；请求回来先核对当前登录账号与任务取消，不对就丢弃不写盘；迁移上传每条发出前核对，换号即中止；迁移不传演示坐标与无名老数据；拉取不并发

## 2. 验证

- [x] 2.1 单测（迁移去重、迁移失败留本机、离线读缓存、到顶念「先删一个」、请求体字段）已写，未执行
- [x] 2.2 编译门禁 `build-for-testing` 通过；`validate-spec-coverage.mjs`（补了生成器 `filter.paths` 两行）、`validate-error-codes.mjs` 通过
- [x] 2.3 真机跑 `FavoritePlaceStoreTests`、`FavoritePlaceSyncTests`（含换账号三条）、`BlindHomeBelowCardTests`、`NearbyVolunteersTests`、`MockAPIClientErrorCodeTests`（负责人统一真机验收）
  - 2026-11-30 真机六批单测共 503 passed、0 failed，换账号三条为 passed，除 `NearbyVolunteersTests` 外四个类已在 #1062 B 组勾掉；`NearbyVolunteersTests` 2026-11-27 真机 13 条通过（见 `add-nearby-volunteers-notice` 2.2）
- [ ] 2.4 真机：旧版本存过收藏的账号升级后进首页，收藏传上云端；删 App 重装登录后收藏还在；飞行模式下收藏、删除念出失败并弹窗（负责人统一真机验收）
