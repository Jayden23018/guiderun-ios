# 陪跑员证书改选填

## Why
负责人 2026-12-09 定：推广期用户少，「先找一束光拿证书，再等审核」劝退试用，宣传也不好做。证书改选填，任何机构的证书都可以传。实名和人脸认证照旧是接单前提。

## What Changes
- 后端接单资格改为：实名与活体都通过，或管理员人工审核放行（blind-run-backend，分支 `claude/cert-optional`）。
- 接单前进度：走人脸路径的不再列「证书」「审核」两步；培训只在后端说它挡着接单时列出。
- 证书页：写明选填、不影响接单、任何证书都行；去掉「一束光助盲跑团」的要求。
- 拒绝人脸、改走人工审核的人不变：仍要上传身份材料并等审核。
- 同步改滑块提示、`VOLUNTEER_NOT_VERIFIED` 文案、派单规则说明、用户协议摘要里的接单条件。

## Impact
- Affected specs: `volunteer-readiness-progress`。
- Affected code: `blindRun/Volunteer/`、`blindRun/Core/Models/`、`blindRun/Shared/DispatchAlgorithmNotice.swift`。
- 后端依赖：后端 PR 合并并部署前，走人脸路径的新人仍会被后端以 `NOT_VERIFIED` 挡住，滑块会说「还没完成实名和人脸认证」，与实际不符。所以后端要先合并部署。
- 培训改非必修不改代码：后台把课程 `is_required` 改成 0。
