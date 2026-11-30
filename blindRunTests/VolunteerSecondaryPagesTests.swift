import XCTest
@testable import blindRun

/// 陪跑员二级页（固定搭档、服务成就、评分、徽章，#697）里会悄悄出错的取舍。
///
/// 这些错了屏幕上仍是一张排版正常的卡片 —— 平均值多算了一个月、徽章墙少了一枚、
/// 好评徽章写了别的徽章的进度 —— 所以写成纯函数，在这里钉住。
/// 每条用例的输入都挑在「对的实现」与「最可能写错的实现」会得出不同结果的地方。
@MainActor
final class VolunteerSecondaryPagesTests: XCTestCase {

    // MARK: - 近 6 个月

    func testRecentMonthsAreSixMonthsEndingWithTheCurrentOneOldestFirst() throws {
        let now = try date(2026, 11, 15)
        let months = VolunteerServiceTrend.recentMonths(endingAt: now, calendar: Self.calendar)
        XCTAssertEqual(months.map(\.month), [6, 7, 8, 9, 10, 11])
        XCTAssertEqual(Set(months.map(\.year)), [2026])
    }

    func testRecentMonthsCrossTheYearBoundary() throws {
        let months = VolunteerServiceTrend.recentMonths(endingAt: try date(2026, 2, 3), calendar: Self.calendar)
        XCTAssertEqual(months.map(\.month), [9, 10, 11, 12, 1, 2])
        XCTAssertEqual(months.map(\.year), [2025, 2025, 2025, 2025, 2026, 2026])
    }

    /// 前 5 个月 = [60, 没读到, 120, 没读到, 0]，本月 200。
    /// 对的平均是 (60 + 120 + 0) / 3 = 60；把没读到当 0 会得 36，把本月算进去会得 95。
    func testPreviousAverageSkipsUnreadMonthsAndExcludesTheCurrentMonth() {
        let months = Self.months([60, nil, 120, nil, 0, 200])
        XCTAssertEqual(VolunteerServiceTrend.previousAverage(months), 60)
    }

    func testSummarySentenceComparesTheCurrentMonthWithThePreviousAverage() {
        XCTAssertEqual(
            VolunteerServiceTrend.summarySentence(Self.months([60, nil, 120, nil, 0, 200])),
            "这个月的陪伴时长比前 5 个月平均多。"
        )
        XCTAssertEqual(
            VolunteerServiceTrend.summarySentence(Self.months([60, nil, 120, nil, 0, 30])),
            "这个月的陪伴时长比前 5 个月平均少。"
        )
    }

    /// 本月没读到时不下结论 —— 当 0 比较会说「比平均少」，那是编的。
    func testNoSummaryWhenTheCurrentMonthWasNotRead() {
        XCTAssertNil(VolunteerServiceTrend.summarySentence(Self.months([60, 60, 60, 60, 60, nil])))
    }

    func testChartIsHiddenOnlyWhenNoMonthWasRead() {
        XCTAssertFalse(VolunteerServiceTrend.hasAnyData(Self.months([nil, nil, nil, nil, nil, nil])))
        XCTAssertTrue(VolunteerServiceTrend.hasAnyData(Self.months([nil, nil, nil, nil, nil, 0])))
    }

    func testDurationPartsSplitNumberAndUnit() {
        XCTAssertEqual(VolunteerServiceTrend.durationParts(760).map(\.value), ["12", "40"])
        XCTAssertEqual(VolunteerServiceTrend.durationParts(760).map(\.unit), ["小时", "分钟"])
        XCTAssertEqual(VolunteerServiceTrend.durationParts(45).map(\.unit), ["分钟"])
    }

    /// 6 个请求里第 3 个失败：那个月记缺失，其余照常 —— 一个月失败不许连坐整张图。
    func testLoaderKeepsOtherMonthsWhenOneRequestFails() async throws {
        let service = MonthlyStub(failingMonth: 8, minutesByMonth: [6: 10, 7: 20, 9: 40, 10: 50, 11: 60])
        let loader = VolunteerServiceTrendLoader()
        await loader.load(service: service, now: try date(2026, 11, 15), calendar: Self.calendar)
        XCTAssertEqual(loader.months?.map(\.minutes), [10, 20, nil, 40, 50, 60])
    }

    // MARK: - 徽章墙

    func testBoardDrawsAllSixteenWithEarnedNextAndLockedStates() {
        let board = VolunteerBadgeBoard.items(Self.achievements(
            badges: [VolunteerBadgeDto(code: "FIRST_RUN", name: "首次陪跑")],
            next: VolunteerNextBadgeDto(code: "RUNS_10", name: "陪跑达人 · 10 次", current: 7, target: 10)
        ))
        // 顺序 = 后端 `VolunteerBadge` 的声明顺序，#1045 的 9 枚追加在原 7 枚之后。
        XCTAssertEqual(board.map(\.id), [
            "FIRST_RUN", "RUNS_10", "RUNS_50", "RUNS_100", "HOURS_10", "HOURS_50", "HIGH_RATED",
            "STREAK_4W", "STREAK_12W", "STREAK_26W", "DISTANCE_50K", "DISTANCE_200K", "DISTANCE_500K",
            "PARTNERS_1", "PARTNERS_3", "PARTNERS_5"
        ])
        XCTAssertEqual(board[0].state, .earned)
        XCTAssertEqual(board[1].state.shortText, "7 / 10")
        XCTAssertEqual(board[1].spoken, "陪跑 10 次，未获得，已完成 7 次，共需 10 次")
        XCTAssertEqual(board[2].state, .locked)
        XCTAssertEqual(VolunteerBadgeBoard.countText(board), "已获得 1 枚 / 共 16 枚")
    }

    /// 后端加了新徽章、App 还没跟上：服务端说你拿到了，这一页就要有它（放「其他」），不许丢。
    func testUnknownEarnedBadgeIsKeptUnderOther() {
        let board = VolunteerBadgeBoard.items(Self.achievements(
            badges: [VolunteerBadgeDto(code: "STREAK_4", name: "连续陪跑 4 周")],
            next: nil
        ))
        XCTAssertEqual(board.count, 17)
        XCTAssertEqual(board.last?.name, "连续陪跑 4 周")
        XCTAssertEqual(board.last?.category, .other)
        XCTAssertEqual(board.last?.state, .earned)
        XCTAssertEqual(board.last?.glyph, VolunteerBadgeFace.unknownGlyph)
        XCTAssertEqual(
            VolunteerBadgeBoard.sections(board).map(\.category),
            [.runs, .hours, .rating, .streak, .distance, .partners, .other]
        )
    }

    /// 时长徽章的进度后端给的是**分钟**：420 / 600 分钟要写成 7 / 10 小时。
    func testHourBadgeProgressIsShownInHours() {
        let next = VolunteerNextBadgeDto(code: "HOURS_10", name: "累计服务 10 小时", current: 420, target: 600)
        XCTAssertEqual(VolunteerBadgeBoard.encouragementText(next), "7 / 10 小时 · 再陪伴 3 小时")
    }

    // MARK: - #1045 新增的 9 枚

    /// 9 个新 code 都进了目录、各归各的类，没有一个落到「其他」。
    /// 漏了一个的话它会被画成「其他」里的奖花，进度条也会整块隐藏。
    func testNewBadgeCodesMapToTheirOwnCategoriesAndUnits() {
        let expected: [(code: String, category: VolunteerBadgeCategory, unit: VolunteerNextBadgeDto.ProgressUnit)] = [
            ("STREAK_4W", .streak, .weeks), ("STREAK_12W", .streak, .weeks), ("STREAK_26W", .streak, .weeks),
            ("DISTANCE_50K", .distance, .meters), ("DISTANCE_200K", .distance, .meters), ("DISTANCE_500K", .distance, .meters),
            ("PARTNERS_1", .partners, .partners), ("PARTNERS_3", .partners, .partners), ("PARTNERS_5", .partners, .partners)
        ]
        for (code, category, unit) in expected {
            XCTAssertEqual(VolunteerBadgeCatalog.entry(for: code)?.category, category, code)
            XCTAssertEqual(VolunteerBadgeFace(code: code).category, category, code)
            XCTAssertEqual(VolunteerNextBadgeDto(code: code, name: nil, current: 0, target: 1).progressUnit, unit, code)
        }
        XCTAssertEqual(VolunteerBadgeCatalog.entry(for: "DISTANCE_200K")?.engraving, "200")
        XCTAssertEqual(VolunteerBadgeCatalog.entry(for: "DISTANCE_200K")?.engravingUnit, "公里")
        XCTAssertEqual(VolunteerBadgeCatalog.entry(for: "STREAK_12W")?.engravingUnit, "周")
        XCTAssertEqual(VolunteerBadgeCatalog.entry(for: "PARTNERS_5")?.engravingUnit, "位")
    }

    /// 三类新奖章与原来三类各占一种形状 + 面色组合，形状只有三种，所以按类别配对：
    /// 里程跟次数同为六边形、连续周数跟时长同为圆章、固定搭档跟评价同为盾形（稿子「④+」那一节）。
    func testNewCategoriesUseTheOutlinesFromTheApprovedProposal() {
        XCTAssertEqual(VolunteerMedalOutline(.streak), .circle)
        XCTAssertEqual(VolunteerMedalOutline(.distance), .hexagon)
        XCTAssertEqual(VolunteerMedalOutline(.partners), .shield)
    }

    /// 里程进度后端给的是**米**：12 345 / 50 000 米要写成 12.3 / 50 公里。
    /// 按米直接显示会写「12345 / 50000 公里」；除 1000 后取整会写「12 / 50」。
    func testDistanceProgressConvertsMetersToKilometres() {
        let next = VolunteerNextBadgeDto(code: "DISTANCE_50K", name: "累计陪跑 50 公里", current: 12_345, target: 50_000)
        XCTAssertEqual(VolunteerBadgeBoard.progressState(next).shortText, "12.3 / 50")
        XCTAssertEqual(VolunteerBadgeBoard.encouragementText(next), "12.3 / 50 公里 · 再陪跑 37.7 公里")
        XCTAssertEqual(next.progressText, "已完成 12.3 / 50 公里")
    }

    /// 快到门槛时不能四舍五入成「50 / 50」——那时勋章还没解锁。还差的往上进，不写「再陪跑 0 公里」。
    func testDistanceProgressNeverRoundsUpToTheTarget() {
        let next = VolunteerNextBadgeDto(code: "DISTANCE_50K", name: nil, current: 49_960, target: 50_000)
        XCTAssertEqual(VolunteerBadgeBoard.progressState(next).shortText, "49.9 / 50")
        XCTAssertEqual(VolunteerBadgeBoard.encouragementText(next), "49.9 / 50 公里 · 再陪跑 0.1 公里")
    }

    /// 连续周数断了要从头来，「再 1 周」不一定兑现：只写进度，读屏说的是「最长连续」。
    func testStreakProgressStatesTheLongestRunWithoutPromisingMore() {
        let next = VolunteerNextBadgeDto(code: "STREAK_4W", name: "连续陪跑 4 周", current: 3, target: 4)
        XCTAssertEqual(VolunteerBadgeBoard.encouragementText(next), "3 / 4 周")
        let state = VolunteerBadgeBoard.progressState(next)
        guard case .inProgress(_, let short, let detail) = state else { return XCTFail("应当有进度：\(state)") }
        XCTAssertEqual(short, "3 / 4")
        XCTAssertEqual(detail, "最长连续 3 周，共需 4 周")
    }

    /// 🔴 固定搭档人数是别人给的、还会降（对方取消收藏或自己退出后徽章会消失，后端 #923）：
    /// 进度不说「再 …」也不说「已完成」；获得条件写明会收回，任何地方都不写「永久」。
    func testPartnerBadgesNeverClaimToBePermanent() throws {
        let next = VolunteerNextBadgeDto(code: "PARTNERS_3", name: "固定搭档 3 位", current: 2, target: 3)
        XCTAssertEqual(VolunteerBadgeBoard.encouragementText(next), "2 / 3 位")
        guard case .inProgress(_, _, let detail) = VolunteerBadgeBoard.progressState(next) else {
            return XCTFail("应当有进度")
        }
        XCTAssertEqual(detail, "已有 2 / 3 位")

        for code in ["PARTNERS_1", "PARTNERS_3", "PARTNERS_5"] {
            let entry = try XCTUnwrap(VolunteerBadgeCatalog.entry(for: code))
            XCTAssertTrue(entry.condition.contains("收回"), "\(code) 的条件没说会收回：\(entry.condition)")
            for banned in ["永久", "一直保留", "永远"] {
                XCTAssertFalse(entry.condition.contains(banned), "\(code)：\(entry.condition)")
                XCTAssertFalse(entry.name.contains(banned), "\(code)：\(entry.name)")
            }
        }
    }

    /// 已获得一枚固定搭档徽章时，弹层那一行（`detailLine`）仍是带「会收回」的条件，不是一句「已获得」了事。
    func testEarnedPartnerBadgeStillSaysItCanBeTakenBack() throws {
        let board = VolunteerBadgeBoard.items(Self.achievements(
            badges: [VolunteerBadgeDto(code: "PARTNERS_1", name: "固定搭档 1 位")],
            next: nil
        ))
        let item = try XCTUnwrap(board.first { $0.id == "PARTNERS_1" })
        XCTAssertEqual(item.state, .earned)
        XCTAssertTrue(item.detailLine.contains("收回"), item.detailLine)
        XCTAssertEqual(board.filter { $0.category == .other }.count, 0, "已知 code 不该落到「其他」")
    }

    /// 首页那一排（只有 DTO 的 `code`）和徽章页（整面墙）画同一枚徽章时是同一个形状与刻字（#701）。
    /// 首页另写一套查表的话，最容易出的错是两边对不上 —— 这里逐枚对撞。
    func testHomeRowAndBadgeWallDrawTheSameFaceForEveryCode() {
        let board = VolunteerBadgeBoard.items(Self.achievements(badges: [], next: nil))
        XCTAssertEqual(board.count, VolunteerBadgeCatalog.entries.count)
        for item in board {
            XCTAssertEqual(VolunteerBadgeFace(code: item.id), item.face, item.id)
        }
    }

    /// 好评是双条件：条数满了也可能拿不到，所以**不说「再 …」**，卡在评分时补一句。
    func testHighRatedEncouragementNeverPromisesTheBadge() {
        let next = VolunteerNextBadgeDto(code: "HIGH_RATED", name: "口碑之星", current: 10, target: 10, blockedBy: "RATING")
        let text = VolunteerBadgeBoard.encouragementText(next)
        XCTAssertEqual(text, "10 / 10 条评价 · 评分未达标")
        XCTAssertFalse(text?.contains("再") ?? true)
    }

    // MARK: - 评分页

    /// 好评徽章那一行只在 `nextBadge` 正好是 `HIGH_RATED` 时写进度。
    /// 下一枚是「陪跑 10 次」时写它的 7 / 10 就是把别的徽章的进度安在好评上。
    func testHighRatedStatusOnlyShowsProgressWhenTheNextBadgeIsHighRated() {
        let runsNext = Self.achievements(badges: [], next: VolunteerNextBadgeDto(code: "RUNS_10", name: nil, current: 7, target: 10))
        XCTAssertEqual(VolunteerSecondaryPagesCopy.highRatedStatus(runsNext), "未获得 · 评价条数和评分都达到要求后获得。")

        let ratedNext = Self.achievements(badges: [], next: VolunteerNextBadgeDto(code: "HIGH_RATED", name: nil, current: 7, target: 10))
        XCTAssertEqual(VolunteerSecondaryPagesCopy.highRatedStatus(ratedNext), "未获得 · 已有 7 / 10 条评价")
    }

    func testRatingLevelsFollowTheContract() {
        XCTAssertEqual(VolunteerRatingLevel(rating: 5).label, "很好")
        XCTAssertEqual(VolunteerRatingLevel(rating: 4).label, "一般")
        XCTAssertEqual(VolunteerRatingLevel(rating: nil).label, "无评分")
        // 旧五星评价对被评人可见：照实说分数，不硬归到「一般」。
        XCTAssertEqual(VolunteerRatingLevel(rating: 3).label, "3 分")
    }

    /// 跑者名客户端再掩码一次：全名进来也只上屏姓氏。
    func testRecentRowMasksTheRunnerNameAgain() {
        XCTAssertEqual(VolunteerSecondaryPagesCopy.recentRowDetail(blindName: "李明", address: "奥林匹克森林公园"), "和李* · 奥林匹克森林公园")
        XCTAssertEqual(VolunteerSecondaryPagesCopy.recentRowDetail(blindName: "李*", address: nil), "和李*")
    }

    // MARK: - 固定搭档

    func testStreakCellsDrawBestWeeksAndLightCurrentWeeks() throws {
        let streak = try XCTUnwrap(PartnerStreakDisplay(currentWeeks: 3, bestWeeks: 7))
        let cells = PartnerStreakCells(streak)
        XCTAssertEqual(cells.total, 7)
        XCTAssertEqual(cells.lit, 3)
        XCTAssertEqual(PartnerStreakCopy.detailStreakProgress(streak), "最好 7 周 · 还差 4 周追平")
    }

    /// 退出了就只说退出：连续周数已经不再累积，再写「连续 3 周」是误导。
    func testOptedOutRowSaysOnlyThatYouLeft() throws {
        let row = PartnerRow(
            userId: 1, name: "陈*", completedRunsTogether: nil, favoritedAt: nil,
            hasOptedOut: true, streak: PartnerStreakDisplay(currentWeeks: 3, bestWeeks: 7), isFavorite: true
        )
        XCTAssertEqual(PartnerStreakCopy.volunteerRowDetail(row), "你已退出")
        XCTAssertEqual(PartnerStreakCopy.volunteerRowSpoken(row), "陈，你已退出")
    }

    // MARK: - 卡名色

    /// 二级页的卡名色与首页同一组（#701）：首页四色 + 主色蓝。
    /// 卡名是字：每个色在白卡（亮）和 `#1C1C1E` 卡（暗）上都要 4.5:1。
    func testCardTitleColorsClearBodyContrastOnBothCardSurfaces() throws {
        let primary = try XCTUnwrap(AppColors.tones.first { $0.name == "primary" }?.tone)
        let titleTones = AppColors.VolunteerHome.cardTitleTones + [("primary", primary)]
        XCTAssertEqual(AppColors.Flow.surfaceTone.light, 0xFFFFFF)
        XCTAssertEqual(AppColors.Flow.surfaceTone.dark, 0x1C1C1E)
        for (name, tone) in titleTones {
            XCTAssertGreaterThanOrEqual(Self.contrast(tone.light, 0xFFFFFF), 4.5, "\(name) 亮色")
            XCTAssertGreaterThanOrEqual(Self.contrast(tone.dark, 0x1C1C1E), 4.5, "\(name) 暗色")
        }
    }

    /// 服务成就页「本月」那一格是天青实心横条，字写在条里：亮色白字、暗色黑字。
    /// 验红：暗色天青偏浅，沿用白字只有约 2.1:1 —— 上面那条不是恒真。
    func testDurationBarInkIsReadableOnTheTealBar() {
        let bar = AppColors.VolunteerHome.durationTealTone
        let ink = AppColors.VolunteerHome.onDurationTealTone
        XCTAssertGreaterThanOrEqual(Self.contrast(bar.light, ink.light), 4.5, "横条里的字 亮色")
        XCTAssertGreaterThanOrEqual(Self.contrast(bar.dark, ink.dark), 4.5, "横条里的字 暗色")
        XCTAssertLessThan(Self.contrast(bar.dark, 0xFFFFFF), 4.5, "暗色天青压白字本该不达标")
    }

    /// 验红：天青暗色档如果直接用 `Flow.stateRunning`（两档同值）就不达标 —— 上面那条不是恒真。
    func testRunningTealIsNotReadableAsTextOnTheDarkCard() {
        XCTAssertLessThan(Self.contrast(AppColors.Flow.stateRunningTone.dark, 0x1C1C1E), 4.5)
    }

    // MARK: - 辅助

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try XCTUnwrap(Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    private static func months(_ minutes: [Int64?]) -> [VolunteerServiceMonth] {
        minutes.enumerated().map { VolunteerServiceMonth(year: 2026, month: 6 + $0.offset, minutes: $0.element) }
    }

    private static func achievements(badges: [VolunteerBadgeDto], next: VolunteerNextBadgeDto?) -> VolunteerAchievementsResponse {
        VolunteerAchievementsResponse(
            totalCompleted: 7,
            totalServiceMinutes: 420,
            totalDistanceMeters: 36_400,
            avgRating: 4.9,
            totalRatings: 7,
            badges: badges,
            nextBadge: next,
            starLevel: nil
        )
    }

    private static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ rgb: UInt32) -> Double {
            let channels = [16, 8, 0].map { shift -> Double in
                let raw = Double((rgb >> UInt32(shift)) & 0xFF) / 255
                return raw <= 0.03928 ? raw / 12.92 : pow((raw + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }
        let la = luminance(a)
        let lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

/// 只有月度列表的桩：指定的那个月抛错，其余按表返回 `serviceMin`。
private struct MonthlyStub: RunRecordServing {
    let failingMonth: Int
    let minutesByMonth: [Int: Int64]

    func record(orderId: Int64) async throws -> RunRecordResponse { throw URLError(.badURL) }

    func monthlyRecords(year: Int, month: Int) async throws -> RunRecordHistoryResponse {
        if month == failingMonth { throw URLError(.timedOut) }
        return RunRecordHistoryResponse(
            role: .volunteer,
            month: RunRecordService.monthQuery(year: year, month: month),
            monthSummary: RunMonthSummary(runs: 1, distanceM: nil, serviceMin: minutesByMonth[month], topPartner: nil),
            items: []
        )
    }

    func postMessage(orderId: Int64, text: String) async throws -> RunRecordMessageResponse { throw URLError(.badURL) }
}
