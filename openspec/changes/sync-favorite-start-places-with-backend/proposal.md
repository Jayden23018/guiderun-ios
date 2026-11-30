# 常用出发地点接后端，本机只作离线缓存（#648）

> 方案由架构师 2026-11-30 经负责人授权代定（负责人 2026-11-30 授权主会话代定方案、按最佳方案修根因）。

## Why

盲人的常用出发地点只存在本机（`FavoritePlaceStore`），换手机、重装、登出再登录都会丢，
而它存在的理由正是「不用再说一遍可能被听错的地名」。后端已经上线 `/api/blind/favorite-addresses`，
本机代码里「后端没有这个能力」的说法已过时。

## What Changes

- 登录的盲人以后端为准：首页出现时拉一次云端列表，存进本机缓存。
- 首次接上时，把本机已有、云端没有的收藏一次性传上去（按坐标判同一个点）；传失败的留在本机，下次再传。
  全部传完后在本机记下「这个账号迁移过了」，之后列表完全以云端为准（别的设备删掉的这边也跟着消失）。
- 收藏、删除先发请求，成功后才改本机缓存。失败时念出原因并弹出提示，列表不变。
- 离线或拉取失败时，列表照常用本机缓存显示，不打扰用户。
- 收藏满了（本机上限仍是 10 个）不再静默挤掉最旧的一条，改为念「先删一个」并弹出提示；
  云端到顶的 400 `FAVORITE_ADDRESS_LIMIT_EXCEEDED` 同样念「先删一个」，不念笼统的「保存失败」。
- 「默认出发地点」仍只存本机（后端没有这个概念）。
- 界面不改（#817 定稿），只换数据来源；多了一个失败提示弹窗。

## Capabilities

### New Capabilities

- `blind-favorite-place-sync`：盲人常用出发地点的云端同步、首次迁移、离线缓存与写失败告知。

### Modified Capabilities

（无。`blind-favorite-place-add` 的各条场景不变，失败分支由新能力规定。）

## Impact

- 代码：`blindRun/BlindRunner/FavoritePlaceStore.swift`、新增 `FavoritePlaceStore+Sync.swift`、
  `blindRun/Core/Services/FavoriteAddressService.swift`、`blindRun/Core/Models/FavoriteAddressModels.swift`、
  `AppState+Services.swift`、三个收藏页的路由外壳（`BlindFavoritePlaceAddPage.swift`、`BlindFavoritePlaceListPage.swift`）、
  首页 `BlindRunnerHomeView.swift`（接上并刷新）、`ErrorModels.swift`（新码）、Mock 新增一个分片。
- 契约：用已有的 `GET/POST /api/blind/favorite-addresses`、`DELETE /api/blind/favorite-addresses/{id}`，不改契约。
  不用 PUT（界面没有改名入口）。
- 隐私：常去地点从「只在本机」变成「存在我们自己的后端」，与订单起点同一类数据、同一个后端；
  本机缓存仍是受保护文件、不进备份，登出清空。
- 后端：不需要改。
