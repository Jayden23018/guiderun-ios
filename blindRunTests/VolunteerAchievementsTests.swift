import XCTest
@testable import blindRun

/// 志愿者成就页（`GET /api/volunteer/achievements`，后端 SPEC-D D1）。
///
/// 这一组守三件事，一件比一件难在 UI 里发现：
///
/// 1. **`badges` 的语义**。契约里它**只含已解锁的勋章**。后端 SPEC-D §D1.2 把「顺手改成
///    全量 + `unlocked` 布尔」列为整份 SPEC 最容易出事的地方：已发版客户端不认识
///    `unlocked`，会把七枚一律当已解锁渲染，而 `openapi-diff` 只看到「加了两个可选字段」，
///    判绿。客户端这边能做的就是钉死「不读 `unlocked`、列表里的每一条都是已解锁」。
/// 2. **国标星级与平台勋章的门槛不是一回事**。平台最高的时长勋章是 50 小时，
///    国标一星要 100 小时。算错一边，志愿者会拿着我们的页面去学校申报然后被退回。
/// 3. **文案不得把展示说成凭据**（民政部令第 67 号）。守卫规则
///    `volunteer-hours-credential` 拦生产代码里的措辞，这里再钉一遍常量本身。
@MainActor
final class VolunteerAchievementsTests: XCTestCase {

    // MARK: - 国标星级：GB/T 40143—2021

    /// 门槛逐条对国标。写死在用例里而不是引用 `hourThresholds` ——
    /// 引用常量的用例在常量被改错时同样绿。
    func testStarThresholdsMatchTheNationalStandard() {
        XCTAssertEqual(VolunteerStarLevel.hourThresholds, [100, 300, 600, 1000, 1500])
    }

    func testNinetyNineHoursIsStillBelowOneStar() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 99 * 60)
        XCTAssertEqual(level.current, 0)
        XCTAssertEqual(level.currentHours, 99)
        XCTAssertEqual(level.nextTarget, 100)
    }

    func testOneHundredHoursReachesOneStar() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 100 * 60)
        XCTAssertEqual(level.current, 1)
        XCTAssertEqual(level.nextTarget, 300)
    }

    func testFifteenHundredHoursIsTheTopAndHasNoNextTarget() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 1500 * 60)
        XCTAssertEqual(level.current, 5)
        XCTAssertNil(level.nextTarget)
    }

    /// 向下取整：99 小时 59 分不是 100 小时。少算而不是多算 ——
    /// 多算的后果是志愿者以为够了、去申报、被退回。
    func testPartialHoursRoundDown() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 100 * 60 - 1)
        XCTAssertEqual(level.currentHours, 99)
        XCTAssertEqual(level.current, 0)
    }

    func testNegativeMinutesDoNotProduceNegativeHours() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: -30)
        XCTAssertEqual(level.currentHours, 0)
        XCTAssertEqual(level.current, 0)
    }

    // MARK: - 服务端值优先于本地推算

    /// 本地推算只是后端 `starLevel` 发布前的过渡。后端一旦给值，就以后端为准 ——
    /// 否则两边算法哪天分叉，界面显示的是客户端那份，而志愿者申报按的是后端那份。
    func testServerStarLevelWinsOverLocalDerivation() throws {
        let json = """
        {"totalCompleted": 3, "totalServiceMinutes": 6000,
         "starLevel": {"current": 2, "currentHours": 301, "nextTarget": 600}}
        """
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(response.resolvedStarLevel.current, 2)
        XCTAssertEqual(response.resolvedStarLevel.currentHours, 301)
    }

    /// 契约承诺 `starLevel` 恒非 null。真缺了的时候要落到本地推算而不是整栏空着 ——
    /// 那一栏空着等于这次改版没做。防御路径，不是常规路径。
    func testMissingStarLevelFallsBackToLocalDerivation() throws {
        let json = #"{"totalCompleted": 42, "totalServiceMinutes": 2520}"#
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        XCTAssertNil(response.starLevel)
        XCTAssertEqual(response.resolvedStarLevel.currentHours, 42)
        XCTAssertEqual(response.resolvedStarLevel.nextTarget, 100)
    }

    // MARK: - badges 的语义（回归门）

    /// 🔴 **这条红了说明有人把 `badges` 当成了「全量 + unlocked」。**
    /// 契约里它只含已解锁的，客户端不读也不该读 `unlocked` 字段。
    func testEveryBadgeInTheListIsTreatedAsUnlocked() throws {
        let json = """
        {"badges": [{"code": "FIRST_RUN", "name": "首次陪跑"},
                    {"code": "RUNS_10", "name": "陪跑达人 · 10 次"}]}
        """
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(response.unlockedBadges.count, 2)
        for badge in response.unlockedBadges {
            XCTAssertTrue(
                VolunteerAchievementsCopy.badgeAccessibilityLabel(badge).hasSuffix("已解锁"),
                "列表里的每一条都必须被当成已解锁；出现「未解锁」说明语义被改了"
            )
        }
    }

    /// 后端往枚举加值而 spec 没跟上时，未知 `code` 不许让整条响应炸掉 ——
    /// 对志愿者是少一个图标，对同一套解码习惯下的盲人端是整页空白。
    func testUnknownBadgeCodeStillRendersWithAFallbackIcon() throws {
        let json = #"{"badges": [{"code": "NIGHT_OWL", "name": "夜跑之星"}]}"#
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        let badge = try XCTUnwrap(response.unlockedBadges.first)
        XCTAssertEqual(badge.displayName, "夜跑之星")
        let face = VolunteerBadgeFace(code: badge.code)
        XCTAssertEqual(face.category, .other)
        XCTAssertEqual(face.glyph, VolunteerBadgeFace.unknownGlyph)
    }

    /// 既没有 `code` 也没有 `name` 的条目渲染出来是一个空格子，
    /// 对读屏用户则是一个没有内容却可聚焦的元素。丢掉它。
    func testBadgesWithoutCodeOrNameAreDropped() throws {
        let json = #"{"badges": [{"code": null, "name": "  "}, {"code": "FIRST_RUN", "name": "首次陪跑"}]}"#
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(response.unlockedBadges.count, 1)
    }

    /// 后端 `9f8606d` 之后的完整形状。
    func testFullBackendShapeDecodes() throws {
        let json = """
        {"totalCompleted": 37, "totalServiceMinutes": 2520, "avgRating": 4.9,
         "totalRatings": 30, "badges": [{"code": "FIRST_RUN", "name": "首次陪跑"}],
         "nextBadge": {"code": "RUNS_50", "name": "陪跑达人 · 50 次", "current": 37, "target": 50},
         "starLevel": {"current": 0, "currentHours": 42, "nextTarget": 100}}
        """
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(response.completedCount, 37)
        XCTAssertEqual(response.resolvedStarLevel.currentHours, 42)
        XCTAssertEqual(response.nextBadge?.progressText, "已完成 37 / 50 次")
    }

    /// 七枚全解锁时 `nextBadge` 是 null，整段不显示。老版本形状（连字段都没有）也要解得出来 ——
    /// 已发版客户端与新客户端会同时在线。
    func testAllBadgesUnlockedMeansNoNextBadge() throws {
        let json = """
        {"totalCompleted": 120, "totalServiceMinutes": 90000,
         "starLevel": {"current": 1, "currentHours": 1500, "nextTarget": null}}
        """
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(json.utf8)
        )
        XCTAssertNil(response.nextBadge)
        XCTAssertNil(response.resolvedStarLevel.nextTarget)
    }

    // MARK: - nextBadge 进度

    func testRunBadgeProgressIsCountedInRuns() throws {
        let next = try decodeNextBadge(
            #"{"code": "RUNS_50", "name": "陪跑达人 · 50 次", "current": 37, "target": 50}"#
        )
        XCTAssertEqual(next.progressText, "已完成 37 / 50 次")
    }

    /// 🔴 `HOURS_*` 的 `current` / `target` 后端给的是**分钟**，不是小时。
    /// 直接拼上去会变成「已完成 360 / 600 小时」—— 一个大 60 倍的谎。
    func testHourBadgeProgressConvertsMinutesToHours() throws {
        let next = try decodeNextBadge(
            #"{"code": "HOURS_10", "name": "累计服务 10 小时", "current": 360, "target": 600}"#
        )
        XCTAssertEqual(next.progressText, "已完成 6 / 10 小时")
    }

    /// 分钟向下取整，与 `starLevel.currentHours` 同口径：599 分钟不是 10 小时。
    func testHourBadgeMinutesRoundDown() throws {
        let next = try decodeNextBadge(
            #"{"code": "HOURS_10", "name": "累计服务 10 小时", "current": 599, "target": 600}"#
        )
        XCTAssertEqual(next.progressText, "已完成 9 / 10 小时")
    }

    func testHighRatedProgressIsCountedInRatings() throws {
        let next = try decodeNextBadge(
            #"{"code": "HIGH_RATED", "name": "口碑之星", "current": 8, "target": 10}"#
        )
        XCTAssertEqual(next.progressText, "已完成 8 / 10 条评价")
    }

    /// 🔴 `HIGH_RATED` 是双条件（均分 ≥ 4.8 **且** ≥ 10 条评价），进度条跟的只是条数 ——
    /// 20 条评价、均分 4.0 会满格但仍未解锁。所以文案一律不许出现「还差 N 就解锁」，
    /// 否则那是一个我们兑现不了的承诺，而且只在少数志愿者身上翻车、极难被发现。
    func testProgressCopyNeverPromisesUnlock() throws {
        let next = try decodeNextBadge(
            #"{"code": "HIGH_RATED", "name": "口碑之星", "current": 10, "target": 10}"#
        )
        let text = try XCTUnwrap(next.progressText)
        XCTAssertFalse(text.contains("还差"))
        XCTAssertFalse(text.contains("解锁"))
        XCTAssertFalse(VolunteerAchievementsCopy.nextBadgeSectionTitle.contains("还差"))
        XCTAssertFalse(
            VolunteerAchievementsCopy.nextBadgeAccessibilityLabel(next).contains("解锁")
        )
    }

    /// 未知 `code` 时契约要求**把整块进度条隐藏**，不是拿一个猜的量词硬拼 ——
    /// 猜错的后果是把分钟念成小时。
    func testUnknownNextBadgeCodeHidesTheProgressBlock() throws {
        let next = try decodeNextBadge(
            #"{"code": "NIGHT_OWL", "name": "夜跑之星", "current": 3, "target": 5}"#
        )
        XCTAssertNil(next.progressUnit)
        XCTAssertNil(next.progressFraction)
        XCTAssertNil(next.progressText)
        XCTAssertEqual(next.displayName, "夜跑之星", "名字仍要显示，隐藏的只是进度条")
    }

    func testNextBadgeWithZeroTargetShowsNoProgressBar() throws {
        let next = try decodeNextBadge(
            #"{"code": "RUNS_10", "name": "陪跑达人 · 10 次", "current": 0, "target": 0}"#
        )
        XCTAssertNil(next.progressFraction, "分母为 0 时不画进度条，也不显示 0/0")
        XCTAssertNil(next.progressText)
    }

    // MARK: - nextBadge.blockedBy（#366）

    /// 🔴 满格（10/10）却没解锁：后端用 `blockedBy = RATING` 说「卡在评分」。
    /// 只看 `current` / `target` 的实现在三处都会给出「10/10」—— 读起来就是「快好了」。
    /// 三处（成就页文本、读屏、首屏徽章格）都要换成「评分还差一点」，且不提阈值 4.8。
    func testFullProgressBlockedByRatingSaysRatingIsShortInEveryPlace() throws {
        let next = try decodeNextBadge(
            #"{"code": "HIGH_RATED", "name": "口碑之星", "current": 10, "target": 10, "blockedBy": "RATING"}"#
        )

        XCTAssertEqual(next.progressText, "已完成 10 / 10 条评价，评分未达标")
        XCTAssertEqual(
            VolunteerAchievementsCopy.nextBadgeAccessibilityLabel(next),
            "下一枚勋章，口碑之星，已完成 10 / 10 条评价，评分未达标"
        )
        XCTAssertEqual(
            VolunteerProfileBadgeRow.nextBadgeCaption(next),
            .init(title: "口碑之星", detail: "评分未达标")
        )

        let spoken = [
            next.progressText ?? "",
            VolunteerAchievementsCopy.nextBadgeAccessibilityLabel(next),
            VolunteerProfileBadgeRow.nextBadgeCaption(next).detail ?? ""
        ]
        for text in spoken {
            XCTAssertFalse(text.contains("解锁"), "满格卡在评分时不能暗示快解锁了：\(text)")
            XCTAssertFalse(text.contains("4.8"), "阈值后端刻意不下发，客户端不许抄：\(text)")
        }
    }

    /// 后端在评分和条数**都不够**时报 `RATING`（`VolunteerBadge.blockedBy`）。
    /// 所以条数不能丢 —— 只说评分会把「条数也不够」藏起来。
    func testRatingBlockKeepsTheCountWhenTheCountIsAlsoShort() throws {
        let next = try decodeNextBadge(
            #"{"code": "HIGH_RATED", "name": "口碑之星", "current": 7, "target": 10, "blockedBy": "RATING"}"#
        )
        XCTAssertEqual(next.progressText, "已完成 7 / 10 条评价，评分未达标")
    }

    /// `RATINGS_COUNT` 与进度条是同一维，进度本身已经在说了 —— 照原样显示。
    /// 这条区分「只对 RATING 补一句」与「blockedBy 非空就补一句」两种实现。
    func testRatingsCountBlockShowsPlainProgress() throws {
        let next = try decodeNextBadge(
            #"{"code": "HIGH_RATED", "name": "口碑之星", "current": 7, "target": 10, "blockedBy": "RATINGS_COUNT"}"#
        )
        XCTAssertEqual(next.progressText, "已完成 7 / 10 条评价")
        XCTAssertEqual(VolunteerProfileBadgeRow.nextBadgeCaption(next).detail, "7/10")
    }

    /// 开放枚举：不认识的值当 null。把 `blockedBy` 解成严格的 Swift 枚举会让**整份**响应
    /// 解码失败 —— 首屏影响力区、徽章一排、成就页一起空白（AGENTS.md「未知枚举值不许整条崩」）。
    func testUnknownBlockedByDoesNotBreakTheWholeResponse() throws {
        let json = #"""
        {
          "totalCompleted": 120,
          "totalServiceMinutes": 7200,
          "avgRating": 4.1,
          "totalRatings": 20,
          "badges": [{"code": "RUNS_100", "name": "陪跑达人 · 100 次"}],
          "nextBadge": {"code": "HIGH_RATED", "name": "口碑之星", "current": 10, "target": 10, "blockedBy": "RESPONSE_RATE"}
        }
        """#
        let response = try JSONDecoder().decode(VolunteerAchievementsResponse.self, from: Data(json.utf8))

        XCTAssertEqual(response.completedCount, 120)
        XCTAssertEqual(response.unlockedBadges.map(\.code), ["RUNS_100"])
        let next = try XCTUnwrap(response.nextBadge)
        XCTAssertEqual(next.progressText, "已完成 10 / 10 条评价", "不认识的值按 null 显示")
    }

    /// 首屏「我的贡献」的主角是最大的那个数。卡在评分时拿满格的「10 / 10」当主角
    /// 正是要避免的误导 —— 让给下面那一行，那一行会说「评分还差一点」。
    func testRatingBlockedBadgeIsNotTheHomeHero() throws {
        let next = try decodeNextBadge(
            #"{"code": "HIGH_RATED", "name": "口碑之星", "current": 10, "target": 10, "blockedBy": "RATING"}"#
        )
        let summary = VolunteerHomeIncentiveSummary(
            favoritedByCount: 0, nextBadge: next, streak: nil, streakPartnerName: nil
        )

        XCTAssertNil(summary.hero)
        XCTAssertTrue(summary.showsBadgeRow)
        XCTAssertTrue(summary.isRenderable)
        XCTAssertTrue(
            VolunteerHomeIncentiveCopy.accessibilityLabel(summary).contains("评分未达标")
        )
    }

    private func decodeNextBadge(_ badgeJSON: String) throws -> VolunteerNextBadgeDto {
        let response = try JSONDecoder().decode(
            VolunteerAchievementsResponse.self,
            from: Data(#"{"nextBadge": \#(badgeJSON)}"#.utf8)
        )
        return try XCTUnwrap(response.nextBadge)
    }

    // MARK: - 无障碍：进度必须是可读的文本，不能只画在进度条里

    /// 进度条对 VoiceOver 是空的。「还差 58 小时」如果只存在于进度条的几何里，
    /// 对看不见屏幕的人这一栏就等于没有内容。
    func testStarProgressIsReadableText() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 42 * 60)
        let text = VolunteerAchievementsCopy.starProgressText(level)
        XCTAssertTrue(text.contains("42"))
        XCTAssertTrue(text.contains("100"))
        XCTAssertTrue(text.contains("还差 58 小时"))
    }

    /// 星级栏合成一个焦点后，朗读文本必须仍然包含「还差多少」——
    /// 合并焦点是为了不让用户听三遍同一个数，不是为了少说话。
    func testStarAccessibilityLabelKeepsTheRemainingHours() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 42 * 60)
        let label = VolunteerAchievementsCopy.starAccessibilityLabel(level)
        XCTAssertTrue(label.contains("还差 58 小时"))
        XCTAssertTrue(label.contains("一星"))
    }

    func testTopStarAccessibilityLabelDoesNotPromiseAFurtherStar() {
        let level = VolunteerStarLevel.derive(totalServiceMinutes: 2000 * 60)
        let label = VolunteerAchievementsCopy.starAccessibilityLabel(level)
        XCTAssertTrue(label.contains("五星"))
        XCTAssertFalse(label.contains("还差"))
    }

    // MARK: - 文案红线（民政部令第 67 号）

    /// 「证明」「证书」「已认证」在这一页是违规措辞，不是措辞偏好：可查验的志愿服务记录
    /// 证明须经志愿服务信息系统出具，我们没有对接。守卫规则 `volunteer-hours-credential`
    /// 拦生产代码，这条钉常量本身 —— 两道都要有，守卫只看改动的文件。
    func testCopyNeverClaimsToBeACredential() {
        let banned = ["证明", "证书", "已认证"]
        let copy = [
            VolunteerAchievementsCopy.navigationTitle,
            VolunteerAchievementsCopy.starSectionTitle,
            VolunteerAchievementsCopy.starSectionStandard,
            VolunteerAchievementsCopy.badgeSectionTitle,
            VolunteerAchievementsCopy.badgeSectionEmpty,
            VolunteerAchievementsCopy.nextBadgeSectionTitle,
            VolunteerAchievementsCopy.disclaimer,
            VolunteerAchievementsCopy.starTitle(current: 0),
            VolunteerAchievementsCopy.starTitle(current: 3),
            VolunteerAchievementsCopy.starProgressText(
                VolunteerStarLevel.derive(totalServiceMinutes: 42 * 60)
            )
        ]
        for text in copy {
            for word in banned {
                XCTAssertFalse(text.contains(word), "「\(word)」出现在成就页文案里：\(text)")
            }
        }
    }

    /// 免责那句必须指出对外申报走哪条路。只说「本页不是凭据」而不说去哪儿办，
    /// 志愿者仍然会拿着这一页去学校。
    func testDisclaimerPointsToTheRealChannel() {
        XCTAssertTrue(VolunteerAchievementsCopy.disclaimer.contains("全国志愿服务信息系统"))
    }

    // MARK: - 勋章墙：主页只露 4 枚

    func testHomeShowsAtMostFourBadges() {
        let badges = (1...7).map { VolunteerBadgeDto(code: "B\($0)", name: "勋章\($0)") }
        XCTAssertEqual(VolunteerBadgeWall.preview(badges).count, 4)
        XCTAssertTrue(VolunteerBadgeWall.hasMore(badges))
        XCTAssertEqual(VolunteerBadgeWall.moreLinkTitle(badges), "查看全部 7 枚勋章")
    }

    func testFourOrFewerBadgesNeedNoSecondaryPage() {
        let badges = (1...4).map { VolunteerBadgeDto(code: "B\($0)", name: "勋章\($0)") }
        XCTAssertEqual(VolunteerBadgeWall.preview(badges).count, 4)
        XCTAssertFalse(VolunteerBadgeWall.hasMore(badges))
    }

    // MARK: - View model：加载失败必须在屏幕上留下东西

    // 这两条以前写不出来：`load()` 住在 `VolunteerServiceRecognitionView` 的 body 里，
    // 三个 `@State` 从外面够不着。搬进 `VolunteerAchievementsViewModel` 之后才有测试面。

    func testLoadedAchievementsClearTheErrorAndStopTheSpinner() async {
        let service = FakeIncentiveService()
        service.volunteerAchievementsResult = .success(
            try! JSONDecoder().decode(
                VolunteerAchievementsResponse.self,
                // ⚠️ 线上的字段名是 `totalCompleted`；`completedCount` 是本地派生的读取器
                // （`VolunteerAchievementsResponse:44`）。照后者写 JSON 会静默解出 0。
                from: Data(#"{"totalCompleted":3,"totalServiceMinutes":180,"badges":[]}"#.utf8)
            )
        )
        let appState = AppState(incentive: service)
        let viewModel = VolunteerAchievementsViewModel()
        viewModel.configure(appState: appState)

        await viewModel.load()

        XCTAssertEqual(viewModel.achievements?.completedCount, 3)
        XCTAssertNotNil(viewModel.state.value, "读到了就该是 .loaded")
        XCTAssertFalse(viewModel.state.isLoading)
    }

    /// 🚨 失败时页面上必须**多**出一行原因加一个「重新加载」，而不是只少几块内容。
    /// `RemoteContent` 只在 `.failed` 时画这两样（并念出来），所以落到 `.failed` 是它的前提。
    func testFailedLoadLeavesAReasonOnScreenInsteadOfAnEmptyPage() async {
        let service = FakeIncentiveService()
        let failure = APIError.serverError(ErrorResponse(code: "INTERNAL_ERROR", message: "服务暂时不可用"))
        service.volunteerAchievementsResult = .failure(failure)
        let appState = AppState(incentive: service)
        let viewModel = VolunteerAchievementsViewModel()
        viewModel.configure(appState: appState)

        await viewModel.load()

        XCTAssertNil(viewModel.achievements)
        guard case .failed(let message) = viewModel.state else {
            return XCTFail("失败后一个字都不留，页面就只是空的 —— 重试入口也不会出现。实际 \(viewModel.state)")
        }
        XCTAssertEqual(message, failure.localizedMessage, "API 错误要说 API 错误自己的那句")
    }

    /// `appState` 是 `weak`：没人持有它时 `load()` 也必须给出可见的失败，不能静默空转。
    func testMissingAppStateStillProducesAVisibleFailure() async {
        let viewModel = VolunteerAchievementsViewModel()

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .failed(message: VolunteerAchievementsViewModel.loadFailure))
    }
}
