# #790 大字号 6 页修改记录（2026-12-06）

负责人 2026-12-06 确认按调度会话预筛的 6 页改（预筛评论见 Jayden23018/guiderun-ios#790）。
依据图：主检出 `docs/ui/reference-screenshots/ax-790-20261205/`（gitignore，worktree 里没有）。

约束：只改这 6 页；默认字号外观不变；不改文案含义；VoiceOver 朗读顺序与 label 不动。
所有改动只在 `dynamicTypeSize.isAccessibilitySize`（AX1–AX5）时生效，常规字号走原来的布局分支。

## 逐页

| 页 | 根因 | 改法 | 文件 |
|---|---|---|---|
| B20 求助中心 | 说明文字（`header`）钉在滚动区外且 `fixedSize`，AX5 下独占整屏，方格的 `ScrollView` 被压成 0 高：看不到方格、也滑不动（巡游用例红的原因）；同一挤压把「收起，返回订单」截断 | AX 档把 `header` 放进方格的滚动区，随方格一起滚 | `blindRun/Safety/SafetyHubView.swift` |
| V16 跑步中帮助面板 | 红色求助键排在滚动内容最后 | AX 档求助键与「没事了，继续跑」钉在面板底部，标题和三行在上面滚 | `blindRun/Volunteer/VolunteerRunningCompanion.swift` |
| V03 新邀请弹层 | 三格数据并排，AX5 下每格不到一指宽，配速折 7 行；接单键排在滚动内容最后 | AX 档三格改上下排、左对齐；待回复形态的「接下这次陪跑 / 这次去不了 / 查看详情」钉在卡底 | `VolunteerInviteSheet.swift`，三格搬到新文件 `VolunteerInviteCard+Metrics.swift` |
| B01 隐私同意 | 两个按钮排在滚动内容最后，AX3 起首屏只有正文 | AX 档按钮钉在卡底，正文在上面滚；卡高仍封顶 85% 屏高；按「先不同意」后自动滚到提示 | `blindRun/Core/PrivacyConsentGateView.swift` |
| V15 陪跑员跑步中 | `RunScreenMetrics.showsKeyCaption` 在 AX 档故意藏掉圆键说明 | 删掉这条判断，说明文字任何字号都显示；AX 档三个键按顶边对齐。数字区本来就能滚（`RunCardsScaffold`），底栏变高挤不掉数字 | `RunScreenStyle.swift` `VolunteerRunningPage.swift` `VolunteerFinishLongPress.swift` |
| V07 陪跑员首页有预约 | 「当前订单」卡左右两列并排、多处 `lineLimit(1)` | AX 档改成从上到下排，每项都不截断；常规字号原样 | `blindRun/Volunteer/VolunteerHomeCards.swift` |

## 决定

- 没用 `ViewThatFits`、没给文字封字号：记忆 `viewthatfits-fails-dynamic-type-audit` 记着这两种写法会让真机审计整页判「改不了字号」。按 `isAccessibilitySize` 分支是那条记忆里验过的写法。
- V15 的说明文字原先是有意藏的（理由是底栏不能滚、会挤掉数字）。核对 `RunCardsScaffold` 后数字区是 `ScrollView`，理由不成立，所以恢复显示。
- 三个文件在 SwiftLint 行数旧账里（`SafetyHubView` 584、`VolunteerInviteSheet` 748、`VolunteerRunningCompanion` 461），棘轮不许变长：邀请卡三格搬到新文件，帮助面板的新段落放进同文件 extension。
- OpenSpec 判小档：只动布局，不动求助触发、状态机和文案。

## 验证进展

- 编译：见 PR。
- 截图：真机 iPhone 当时离线，iPad 只走 Wi-Fi（UI 测试要 USB），见 PR 与 #790 报告里的最终状态。
