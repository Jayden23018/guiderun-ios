//
//  AccessibilityAuditTests.swift
//  blindRunUITests
//
//  这是一个盲人 App。AGENTS.md 第 8 节和 skill `aidrun-a11y-voice` 对 VoiceOver、
//  64pt 触达、「重复当前状态」按钮有硬性要求，但此前**没有一条自动检查**。
//
//  `performAccessibilityAudit`（Xcode 15+）做的是 Accessibility Inspector 那套静态检查：
//  缺 label、文本被截断、对比度不足、不支持 Dynamic Type。它不驱动 VoiceOver，
//  所以「遍历顺序」「重复当前状态存在」这类语义要求仍需单独断言 —— 见本文件后半。
//
//  只能真机跑（高德无 arm64-sim slice，模拟器通道永久不可用）：
//    scripts/device-test.sh -only-testing:blindRunUITests/AccessibilityAuditTests
//

import XCTest

final class AccessibilityAuditTests: XCTestCase {

    override func setUpWithError() throws {
        // 默认 false 会在第一个问题就停下，那样一次只能看见一条。
        // 无障碍审计的价值恰恰在于一次列全，所以这里反过来。
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - 静态审计

    @MainActor
    func testBlindRunnerHomePassesAccessibilityAudit() throws {
        // 内联 guard 而不是抽成 helper：只有内联的 `#available` 才能让编译器
        // 在后续语句里窄化可用性，helper 里 throw XCTSkip 编译不过。
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
                .waitForExistence(timeout: 20),
            "盲人首页没起来，后面的审计结果没有意义"
        )
        try audit(app)
    }

    @MainActor
    func testBlindBookingPassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome()
        let start = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()

        XCTAssertTrue(waitForBookingScreen(app), "约跑页没起来")
        try audit(app)
    }

    /// 志愿者服务成就页。
    ///
    /// **这条是补一个真实的覆盖缺口，不是凑数。** 2026-08-13 之前本文件 9 条用例**全在盲人端**，
    /// 志愿者端一条审计都没有 —— 于是「跑了无障碍门」和「新页面被审计过」是两回事，
    /// 而门是绿的。志愿者里同样有低视力用户（`VisionLevel.LOW_VISION` 在数据模型里是一等公民）。
    ///
    /// 这一页值得单独审计的地方：两个进度条（国标星级 / 下一枚勋章）都被 `accessibilityHidden`，
    /// 进度靠独立文本节点承载；星级栏与勋章行各自 `children: .combine` 成一个焦点。
    /// 这几处都是「看着对、读屏是空的」的高发形态。
    @MainActor
    func testVolunteerAchievementsPassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchVolunteerHome()

        // 入口在首屏徽章区的「全部 N 枚 ›」（2026-09-14 改版前是底部那排「记录 / 成就 / 设置」）。
        // SwiftUI 不渲染屏幕外的内容，直接断言会假失败 —— 先往下滚（commit 4cee939 的同一个坑）。
        let entry = achievementsEntry(app)
        XCTAssertTrue(entry.exists, "志愿者首屏没有「成就」入口，后面的审计没有意义")
        entry.tap()

        let page = app.descendants(matching: .any)["volunteerServiceRecognitionView"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15), "成就页没起来，审计结果没有意义")

        // 页面自己要发一次 `GET /api/volunteer/achievements`（Mock 直接返回），
        // 数据没到之前屏幕上只有一个 ProgressView，那时审计等于审计一个空页。
        let starSection = app.descendants(matching: .any)["volunteerStarLevelSection"].firstMatch
        XCTAssertTrue(starSection.waitForExistence(timeout: 15), "国标星级栏没渲染出来")

        try audit(app)
    }

    /// 「添加空闲时间」先弹选择页，不再直接存一段固定的周六 07:00–09:00。
    /// 按「取消」不加任何一段 —— 旧实现点一下就落库，这里第一步就会红。
    @MainActor
    func testAddingAvailabilitySlotOpensThePickerFirst() throws {
        let app = launchVolunteerHome()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "底部标签栏不在")
        tabBar.buttons["我的"].tap()

        let entry = app.descendants(matching: .any)["volunteerScheduleSettingsEntry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "设置页没有空闲时间入口")
        entry.tap()

        let add = app.buttons["volunteerScheduleAddButton"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "空闲时间页没有「添加」")
        let rowsBefore = slotRows(app).count
        add.tap()

        XCTAssertTrue(
            app.navigationBars["添加空闲时段"].waitForExistence(timeout: 5),
            "点「添加」没有弹出选择星期和时间的页面"
        )
        app.buttons["volunteerScheduleEditorCancel"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5), "取消后没回到空闲时间页")
        XCTAssertEqual(slotRows(app).count, rowsBefore, "取消了却多出一段空闲时间")
    }

    /// 「按日期添加」（#455）：弹出的是**日期**选择不是星期选择，日期一行与每个日期选项不小于 64pt；
    /// 取消不加；改选明天后完成，列表多一行「仅 M月D日（周X）」，星期是明天的。
    @MainActor
    func testAddingOneOffAvailabilitySlotPicksADate() throws {
        let app = launchVolunteerHome()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "底部标签栏不在")
        tabBar.buttons["我的"].tap()

        let entry = app.descendants(matching: .any)["volunteerScheduleSettingsEntry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "设置页没有空闲时间入口")
        entry.tap()

        let add = app.buttons["volunteerScheduleAddOneOffButton"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "空闲时间页没有「按日期添加」")
        if !add.isHittable { app.swipeUp() }
        XCTAssertGreaterThanOrEqual(add.frame.height, 64, "「按日期添加」触达不足 64pt")
        let rowsBefore = slotRows(app).count

        add.tap()
        XCTAssertTrue(app.navigationBars["按日期添加"].waitForExistence(timeout: 5), "没弹出按日期添加页")
        let datePicker = app.descendants(matching: .any)["volunteerScheduleEditorDatePicker"].firstMatch
        XCTAssertTrue(datePicker.waitForExistence(timeout: 5), "按日期添加页没有日期选择")
        XCTAssertGreaterThanOrEqual(datePicker.frame.height, 64, "日期选择触达不足 64pt")
        XCTAssertFalse(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "星期")).firstMatch.exists,
            "一次性时段不该能选星期"
        )
        app.buttons["volunteerScheduleEditorCancel"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5), "取消后没回到空闲时间页")
        XCTAssertEqual(slotRows(app).count, rowsBefore, "取消了却多出一段空闲时间")

        // 第二次：把预选的今天换成明天 —— 走一遍日期列表，并验星期跟着日期换。
        // App 按本机时区的公历日取「今天」（`VolunteerAvailableTimeSlot.todayString`），这里同口径。
        let calendar = Calendar(identifier: .gregorian)
        let tomorrowDate = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: Date()))
        let tomorrow = calendar.dateComponents([.month, .day, .weekday], from: tomorrowDate)
        let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let tomorrowText = "\(tomorrow.month ?? 0)月\(tomorrow.day ?? 0)日（\(weekdayNames[(tomorrow.weekday ?? 1) - 1])）"

        add.tap()
        XCTAssertTrue(app.navigationBars["按日期添加"].waitForExistence(timeout: 5))
        datePicker.tap()
        let option = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", tomorrowText)).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "日期列表里没有明天「\(tomorrowText)」")
        if !option.isHittable { app.swipeUp() }
        XCTAssertGreaterThanOrEqual(option.frame.height, 64, "日期选项一行触达不足 64pt")
        option.tap()
        XCTAssertTrue(app.navigationBars["按日期添加"].waitForExistence(timeout: 5), "选完日期没回到编辑页")
        app.buttons["volunteerScheduleEditorDone"].tap()

        let expected = "仅 \(tomorrowText)"
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", expected)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "完成后列表里没有「\(expected)」这一行")
        if !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.label.contains("07:00 – 09:00"), "读屏没念出时间段：\(row.label)")
    }

    /// 等滚动停稳再审计：`element` 的 frame 连续两次读数相同才返回（#466）。
    /// 不用固定 sleep：滚得快时白等，滚得慢时不够。
    /// 注：10-19 那条「09:00 – 12:00」Contrast failed 当时归到「没停稳就取样」，#480 查实不是 ——
    /// 是那一行被屏幕上沿切得只剩 1.3pt，见 `audit` 里的说明。
    func waitUntilSettled(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeout)
        var last = element.frame
        while Date() < deadline {
            usleep(250_000)
            let now = element.frame
            if now == last { return }
            last = now
        }
        XCTFail("\(element.identifier) 的位置 \(timeout) 秒内没停稳，审计会在滚动中取样")
    }

    /// 空闲时间页的时段行（不含两枚添加行）。页面不是 `List`，没有 cell 可数（#466）。
    private func slotRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(identifier: "volunteerScheduleSlotRow")
    }

    /// 编辑页「删除这一段」（#466 起取代左滑删除）：≥64pt、读屏念出删哪一段、先确认；
    /// 「取消」什么都不删，「确认删除」只删这一段 —— 另一段每周时段还在。
    @MainActor
    func testDeletingAnAvailabilitySlotFromTheEditorAsksFirstAndRemovesOnlyThatSlot() throws {
        let app = launchVolunteerHome()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "底部标签栏不在")
        tabBar.buttons["我的"].tap()
        let entry = app.descendants(matching: .any)["volunteerScheduleSettingsEntry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "设置页没有空闲时间入口")
        entry.tap()

        // 预置资料里有「周六 09:00 – 12:00」「周日 09:00 – 12:00」两段。
        let saturday = slotRows(app).matching(NSPredicate(format: "label BEGINSWITH %@", "周六")).firstMatch
        XCTAssertTrue(saturday.waitForExistence(timeout: 10), "列表里没有周六那段")
        let rowsBefore = slotRows(app).count
        let saturdayLabel = saturday.label
        saturday.tap()

        let delete = app.buttons["volunteerScheduleEditorDelete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "编辑已有一段没有「删除这一段」")
        if !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.isHittable, "「删除这一段」点不到")
        XCTAssertGreaterThanOrEqual(delete.frame.height, 64, "「删除这一段」触达不足 64pt")
        XCTAssertEqual(delete.label, "删除这一段，\(saturdayLabel)", "读屏没念出删的是哪一段，或不含看得见的「删除这一段」")

        // 取消：仍在编辑页，什么都没删。
        delete.tap()
        let alert = app.alerts["确认删除这一段"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "按删除没有先确认")
        alert.buttons["取消"].tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "取消确认后不在编辑页了")

        // 确认删除：回到列表，只少周六那一段。
        delete.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["确认删除"].tap()
        let addWeekly = app.buttons["volunteerScheduleAddButton"].firstMatch
        XCTAssertTrue(addWeekly.waitForExistence(timeout: 5), "删除后没回到空闲时间页")
        XCTAssertTrue(saturday.waitForNonExistence(timeout: 5), "周六那段还在")
        XCTAssertEqual(slotRows(app).count, rowsBefore - 1, "删掉的不止一段")
        XCTAssertTrue(
            slotRows(app).matching(NSPredicate(format: "label BEGINSWITH %@", "周日")).firstMatch.exists,
            "周日那段被一起删了"
        )
    }

    /// 「空闲时间」页与它的两种编辑页的整页审计（#466）：亮 / 暗、默认字号 / 最大字号各一遍。
    /// 这一页 #455 之前从没被审计过，第一次审就报了 11 条（工具栏「取消」「完成」、组标题、页脚、两枚添加行）。
    /// 每一态都截图，前后对比和判误报都靠它。
    @MainActor
    func testVolunteerAvailabilityPagesPassAccessibilityAuditInLightDarkAndLargestText() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("performAccessibilityAudit 需要 iOS 17") }
        let variants: [(name: String, environment: [String: String], arguments: [String])] = [
            ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
            ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
            ("ax5-light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
            ("ax5-dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        for variant in variants {
            let app = launchVolunteerHome(extraEnvironment: variant.environment, extraArguments: variant.arguments)
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "\(variant.name)：底部标签栏不在")
            tabBar.buttons["我的"].tap()
            let entry = app.descendants(matching: .any)["volunteerScheduleSettingsEntry"].firstMatch
            XCTAssertTrue(waitForScrolledEntry(entry, in: app), "\(variant.name)：设置页没有空闲时间入口")
            for _ in 0..<6 where !entry.isHittable { app.swipeUp() }
            entry.tap()

            // 按日期添加的编辑页（日期一行是 #455 新加的）。
            let addOneOff = app.buttons["volunteerScheduleAddOneOffButton"].firstMatch
            XCTAssertTrue(addOneOff.waitForExistence(timeout: 10), "\(variant.name)：没有「按日期添加」")
            for _ in 0..<6 where !addOneOff.isHittable { app.swipeUp() }
            addOneOff.tap()
            XCTAssertTrue(app.navigationBars["按日期添加"].waitForExistence(timeout: 5), "\(variant.name)：没弹出按日期添加页")
            waitUntilSettled(app.descendants(matching: .any)["volunteerScheduleEditorDatePicker"].firstMatch)
            attachScreenshot(app, name: "availability-oneoff-editor-\(variant.name)")
            try audit(app)
            // 「日期」推出的日期列表页（#466 起自己画的那一页）。
            app.descendants(matching: .any)["volunteerScheduleEditorDatePicker"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["日期"].waitForExistence(timeout: 5), "\(variant.name)：没推出日期列表")
            waitUntilSettled(app.navigationBars["日期"])
            attachScreenshot(app, name: "availability-date-list-\(variant.name)")
            try audit(app)
            app.navigationBars["日期"].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["按日期添加"].waitForExistence(timeout: 5), "\(variant.name)：没退回按日期添加页")
            app.buttons["volunteerScheduleEditorDone"].tap()

            // 列表页：新增了一段之后审（有一行时段 + 两枚添加行 + 组标题 + 页脚）。
            let addWeekly = app.buttons["volunteerScheduleAddButton"].firstMatch
            XCTAssertTrue(addWeekly.waitForExistence(timeout: 10), "\(variant.name)：完成后没回到空闲时间页")
            waitUntilSettled(addOneOff)
            attachScreenshot(app, name: "availability-list-\(variant.name)")
            try audit(app)
            // 页面是常驻 ScrollView（#466）：自上而下 = 组标题 → 时段行 → 两枚添加 → 页脚，读屏同一顺序。
            let header = app.staticTexts["这些时间里有合适的陪跑，会邀请你"].firstMatch
            let firstRow = slotRows(app).firstMatch
            XCTAssertTrue(header.exists && firstRow.exists, "\(variant.name)：组标题或时段行不在")
            XCTAssertLessThan(header.frame.minY, firstRow.frame.minY, "\(variant.name)：组标题不在时段行上面")
            XCTAssertLessThan(firstRow.frame.minY, addWeekly.frame.minY, "\(variant.name)：时段行不在添加行上面")
            XCTAssertLessThan(addWeekly.frame.minY, addOneOff.frame.minY, "\(variant.name)：两枚添加行顺序反了")
            // 最后一行要滚得出来，且不能被标签栏盖住（二级页藏栏，记忆 `tab-bar-clips-the-last-line-of-secondary-pages`）。
            for _ in 0..<6 where !addOneOff.isHittable { app.swipeUp() }
            XCTAssertTrue(addOneOff.isHittable, "\(variant.name)：滚到底也点不到「按日期添加」")
            XCTAssertFalse(app.tabBars.firstMatch.isHittable, "\(variant.name)：二级页底部露出了标签栏")
            waitUntilSettled(addOneOff)
            attachScreenshot(app, name: "availability-list-bottom-\(variant.name)")
            // 滚到底再审一遍（#480 加回）：AX5 下最上面那一行只露 1.3pt，`.contrast` 拿这一条像素
            // 判失败。`audit` 现在把这种被屏幕边缘切掉的元素滚到整个露出再判，这一步就是它的回归门。
            try audit(app)

            // 每周时段的编辑页：同一个编辑视图，日期一行换成「星期」。新增时没有「删除这一段」。
            for _ in 0..<6 where !addWeekly.isHittable { app.swipeDown() }
            addWeekly.tap()
            XCTAssertTrue(app.navigationBars["添加空闲时段"].waitForExistence(timeout: 5), "\(variant.name)：没弹出添加空闲时段页")
            waitUntilSettled(app.navigationBars["添加空闲时段"])
            XCTAssertFalse(app.buttons["volunteerScheduleEditorDelete"].exists, "\(variant.name)：新增时不该有「删除这一段」")
            attachScreenshot(app, name: "availability-weekly-editor-\(variant.name)")
            try audit(app)
            app.buttons["volunteerScheduleEditorCancel"].tap()

            // 编辑已有一段：底部有「删除这一段」。点刚加的那段一次性时段，顺带审到只读的「日期」一行。
            let row = slotRows(app).matching(NSPredicate(format: "label BEGINSWITH %@", "仅 ")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(variant.name)：取消后没回到列表")
            for _ in 0..<6 where !row.isHittable { app.swipeDown() }
            row.tap()
            let delete = app.buttons["volunteerScheduleEditorDelete"].firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 5), "\(variant.name)：编辑已有一段没有「删除这一段」")
            for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
            waitUntilSettled(delete)
            attachScreenshot(app, name: "availability-existing-editor-\(variant.name)")
            try audit(app)
            app.buttons["volunteerScheduleEditorCancel"].tap()
            app.terminate()
        }
    }

    /// 邀请卡（派单弹出的底部卡）整张过审计。
    ///
    /// 2026-09-23 补：星火页用 `ViewThatFits { 原样; ScrollView { 原样 } }` 时，真机审计把整页
    /// 每个文字都判成「改不了字号」，而邀请卡是同一种写法、此前没有任何审计用例覆盖。
    /// 卡片靠 `seedInvites` 弹出（UI 测试关着 WebSocket，派单推送到不了）。
    @MainActor
    func testVolunteerInviteSheetPassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchVolunteerHome(seedInvites: 1)
        XCTAssertTrue(
            app.buttons["接下这次陪跑"].firstMatch.waitForExistence(timeout: 20),
            "邀请卡没弹出来，后面的审计结果没有意义"
        )
        try audit(app)
    }

    /// AX5 下整张卡装不进一屏：常驻 `ScrollView` 要让两个回复按钮滚得到、点得到（#181 换掉 `ViewThatFits` 的主要收益，代码复核 B）。
    @MainActor
    func testVolunteerInviteSheetScrollsToItsButtonsAtTheLargestTextSize() throws {
        let app = launchVolunteerHome(
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
            seedInvites: 1
        )
        let accept = app.buttons["接下这次陪跑"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 20), "邀请卡没弹出来")
        for _ in 0..<6 where !accept.isHittable { app.swipeUp() }
        XCTAssertTrue(accept.isHittable, "AX5 下滚到底也点不到「接下这次陪跑」")
        let decline = app.buttons["volunteerInviteDeclineButton"].firstMatch
        for _ in 0..<3 where !decline.isHittable { app.swipeUp() }
        XCTAssertTrue(decline.isHittable, "AX5 下点不到「这次去不了」")
        XCTAssertGreaterThanOrEqual(decline.frame.height, 44, "「这次去不了」触达不足 44pt（label 里那层 frame 没生效）")
    }

    /// 陪跑员端的底部三标签（设计交付 v3 §4.1）。
    ///
    /// 改版前这三样只有一条路：「记录」在首屏「最近一次」旁的「全部 ›」里、「我的」是首屏
    /// 右上角一枚齿轮。**那两个旧入口刻意保留着**，所以「首屏还能进到设置」不足以证明
    /// 标签栏还在 —— 这条断的是标签栏本身，以及切过去之后目标页真的渲染出来了。
    ///
    /// 🚩 顺手钉住「订单页不带标签栏」的反面：那一族页面藏标签栏的前提是返回箭头一直在
    /// （见 `VolunteerInServiceView` 上那段注释），这里不重复验，由服务页自己的用例覆盖。
    @MainActor
    func testVolunteerTabBarOffersHomeRecordsAndProfile() throws {
        let app = launchVolunteerHome()
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerProfileIdentityRow"].firstMatch
                .waitForExistence(timeout: 20),
            "陪跑员首页没起来"
        )

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "底部标签栏不在")
        for title in ["首页", "星火", "记录", "我的"] {
            XCTAssertTrue(
                tabBar.buttons[title].exists,
                "标签栏缺少「\(title)」—— 设计交付 v3 §4.1 的三个 + 调试版的星火页"
            )
        }

        tabBar.buttons["星火"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["xinghuoSummary"].firstMatch.waitForExistence(timeout: 15),
            "「星火」tab 没到星火页"
        )

        tabBar.buttons["记录"].tap()
        XCTAssertTrue(
            app.navigationBars["陪跑记录"].waitForExistence(timeout: 15),
            "「记录」tab 没到陪跑记录页"
        )

        tabBar.buttons["我的"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerScheduleSettingsEntry"].firstMatch
                .waitForExistence(timeout: 15),
            "「我的」tab 没到设置页 —— 空闲时间是那一页的第一组，它不在就说明挂错了页面"
        )

        tabBar.buttons["首页"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerProfileIdentityRow"].firstMatch
                .waitForExistence(timeout: 15),
            "切不回首页"
        )
    }

    /// 进度条对 VoiceOver 是空的 —— 「还差多少小时」必须作为**可读文本**存在。
    ///
    /// 审计查不出这一条：它只查「有没有 label」，查不出「这一栏丢了唯一一条有信息量的内容」。
    /// 把进度只画进进度条、不留文本节点，对看不见屏幕的人这一栏就等于没有内容，
    /// 而静态审计全绿。
    @MainActor
    func testVolunteerStarLevelExposesRemainingHoursAsText() throws {
        let app = launchVolunteerHome()

        let entry = achievementsEntry(app)
        XCTAssertTrue(entry.exists)
        entry.tap()

        let starSection = app.descendants(matching: .any)["volunteerStarLevelSection"].firstMatch
        XCTAssertTrue(starSection.waitForExistence(timeout: 15), "国标星级栏没渲染出来")

        // 星级栏合成一个焦点，所以断言打在它的 label 上 —— 那正是 VoiceOver 会念的整句。
        let spoken = starSection.label
        XCTAssertTrue(
            spoken.contains("小时"),
            "星级栏念不出小时数，进度只剩进度条 —— 对读屏用户这一栏是空的。实际念出：\(spoken)"
        )
        XCTAssertTrue(
            spoken.contains("还差") || spoken.contains("最高星级"),
            "星级栏既没说还差多少，也没说已到顶。实际念出：\(spoken)"
        )
        // 民政部令第 67 号：这一页是展示不是凭据，措辞红线同样要在真机上成立。
        for banned in ["证明", "证书", "已认证"] {
            XCTAssertFalse(spoken.contains(banned), "星级栏念出了违规措辞「\(banned)」：\(spoken)")
        }
        // Mock 志愿者累计 1 小时、零星：成就页与首屏同一句正向说法（2026-10-06 起三处统一），
        // 不再念「尚未达到一星」。
        XCTAssertFalse(spoken.contains("尚未"), "星级栏还在用否定说法：\(spoken)")
    }

    // MARK: - 位置轨迹的单独同意（#368）

    /// 约跑路由本身过闸：没有同意记录先出同意页；拒绝回首页并留下后果说明；同意才进约跑页。
    ///
    /// 用 `AIDRUN_UI_TEST_FORCE_LOCATION_TRACK_CONSENT` 走真实路径 —— 默认 UI 用例跳过这道同意。
    @MainActor
    func testBlindBookingAsksForLocationTrackConsentFirstAndDeclineReturnsHome() throws {
        let app = launchBlindHome(
            extraEnvironment: ["AIDRUN_UI_TEST_FORCE_LOCATION_TRACK_CONSENT": "1"],
            tapsAfterLaunch: true
        )
        let start = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()

        let consent = app.descendants(matching: .any)["blindLocationTrackConsentView"].firstMatch
        XCTAssertTrue(consent.waitForExistence(timeout: 20), "没有先弹出位置轨迹同意页")
        // UI 用例强制演示定位 = 系统定位已决定，所以说明页上「继续」与「不同意」都在（#776）。
        let agree = app.buttons["blindLocationTrackConsentContinueButton"].firstMatch
        let decline = app.buttons["blindLocationTrackConsentDeclineButton"].firstMatch
        XCTAssertTrue(agree.exists && decline.exists)
        XCTAssertGreaterThanOrEqual(agree.frame.height, 64, "继续按钮低于 64pt")
        XCTAssertGreaterThanOrEqual(decline.frame.height, 64, "不同意按钮低于 64pt")
        XCTAssertFalse(app.descendants(matching: .any)["matchFirstBookingPage"].firstMatch.exists,
                       "没同意就不该进约跑页")

        decline.tap()

        let notice = app.descendants(matching: .any)["blindBookingTrackConsentDeclinedNotice"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 20), "拒绝后首页没有留下后果说明")
        XCTAssertTrue(start.waitForExistence(timeout: 5), "拒绝后应回到首页")
        XCTAssertFalse(consent.exists, "拒绝后同意页没有关闭")

        // 再点一次：仍然要问（拒绝不是同意）；这次同意 → 进约跑页。
        start.tap()
        XCTAssertTrue(consent.waitForExistence(timeout: 20), "拒绝过的人再点预约，仍要先问")
        app.buttons["blindLocationTrackConsentContinueButton"].firstMatch.tap()
        XCTAssertTrue(waitForBookingScreen(app), "同意后没有进约跑页")
    }

    /// 滑开接单开关时没有同意记录：先盖同意页（背后的滑块不在读屏树里）；拒绝 → 开关仍关、留下说明；同意 → 开启并进接单主页。
    @MainActor
    func testVolunteerTurningOnAsksForLocationTrackConsentFirst() {
        let app = launchVolunteerHome(
            available: false,
            extraEnvironment: ["AIDRUN_UI_TEST_FORCE_LOCATION_TRACK_CONSENT": "1"]
        )
        let slider = app.descendants(matching: .any)["volunteerAvailabilitySlider"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 25), "滑动 CTA 没渲染出来")
        func slideOpen() {
            slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
                .press(
                    forDuration: 0.1,
                    thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
                )
        }

        slideOpen()
        let consent = app.descendants(matching: .any)["volunteerLocationTrackConsentView"].firstMatch
        XCTAssertTrue(consent.waitForExistence(timeout: 20), "滑开开关时没有先弹出位置轨迹同意页")
        let decline = app.buttons["volunteerLocationTrackConsentDeclineButton"].firstMatch
        XCTAssertTrue(decline.exists)
        XCTAssertGreaterThanOrEqual(decline.frame.height, 64, "不同意按钮低于 64pt")
        XCTAssertFalse(slider.exists, "同意页弹出时背后的滑块仍在无障碍树里")
        XCTAssertFalse(app.descendants(matching: .any)["volunteerDispatchHubAcceptingPill"].firstMatch.exists,
                       "没同意就不该进接单主页")

        decline.tap()

        let notice = app.descendants(matching: .any)["volunteerTrackConsentDeclinedNotice"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 20), "拒绝后滑块上方没有后果说明")
        XCTAssertTrue(app.buttons["向右滑动，我现在有空陪跑"].waitForExistence(timeout: 10), "拒绝后开关应保持关闭")
        XCTAssertFalse(app.descendants(matching: .any)["volunteerDispatchHubAcceptingPill"].firstMatch.exists)

        slideOpen()
        XCTAssertTrue(consent.waitForExistence(timeout: 20), "拒绝过的人再滑开关，仍要先问")
        app.buttons["volunteerLocationTrackConsentContinueButton"].firstMatch.tap()
        let hubPill = app.descendants(matching: .any)["volunteerDispatchHubAcceptingPill"].firstMatch
        XCTAssertTrue(hubPill.waitForExistence(timeout: 20), "同意后没有开启并进入接单主页")
    }

    /// 同行态的根部同意页（#414）：已约好的单在出发态、本机没有志愿者位置轨迹同意 ⇒ 同意页盖住整个界面，
    /// 背后订单页的主按钮不在读屏树里；拒绝 ⇒ 根视图横幅说清「没有共享位置」。
    ///
    /// `AIDRUN_UI_TEST_MOCK_ESCORT_SESSION`：Mock 没有 WebSocket，不开它同行会话根本不跑（#368 时这条红在这里）。
    /// 同一条也守着「系统授权框不早于告知」：冷启动进订单页的路上任何一处无闸的 `requestPermission()`
    /// 都会撞上 `LocationService.trackConsentPreconditionForDebug` 的断言，App 当场崩掉。
    @MainActor
    func testVolunteerEscortStateCoversScreenWithTrackConsentAndDeclineShowsBanner() {
        // `available: false`：只测根部这张本身。接单开关开着时两处要问同一件事，那一种由
        // `testVolunteerStandbyAndEscortStateAskTrackConsentOnlyOnce` 守着（#420）。
        let app = launchVolunteerHome(
            seedOrderStatus: "DRIVER_EN_ROUTE",
            available: false,
            extraEnvironment: [
                "AIDRUN_UI_TEST_FORCE_LOCATION_TRACK_CONSENT": "1",
                "AIDRUN_UI_TEST_MOCK_ESCORT_SESSION": "1",
            ]
        )
        let consent = app.descendants(matching: .any)["volunteerLocationTrackConsentView"].firstMatch
        XCTAssertTrue(
            consent.waitForExistence(timeout: 25),
            "进入出发态时没有盖上位置轨迹同意页（App 状态 \(app.state.rawValue)；1 = 没在运行，多半是某处无闸的 requestPermission() 撞上了调试断言）"
        )
        XCTAssertEqual(app.state, .runningForeground,
                       "App 不在前台 —— 多半是同意页之前调了 requestPermission()，撞上了调试断言")
        // 等满一段而不是只看一眼：同意页常在根路由还在「正在恢复账号资料」时就盖上来，订单页是之后才加载的。
        // 只看一眼会在订单页出现之前就判过（2026-10-15 真机首跑正是这样：随后订单页整棵回到了读屏树里）。
        let primary = app.buttons["volunteerOrderFlowPrimaryButton"].firstMatch
        XCTAssertFalse(primary.waitForExistence(timeout: 8), "同意页盖着时背后订单页的主按钮出现在读屏树里")

        // 两个按钮在长文案下面、屏幕之外，`tap()` 不会替这一页滚动（首跑点空了）。
        let decline = app.buttons["volunteerLocationTrackConsentDeclineButton"].firstMatch
        XCTAssertTrue(decline.exists)
        for _ in 0..<6 where !decline.isHittable { consent.swipeUp() }
        XCTAssertTrue(decline.isHittable, "滚到底了「先不同意」仍点不到")
        decline.tap()

        let banner = app.descendants(matching: .any)["liveEscortHealthBanner"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "拒绝后根视图没有出现同行位置横幅")
        XCTAssertTrue(banner.label.contains("没有共享位置"), "横幅说的不是拒绝的后果：\(banner.label)")
        XCTAssertFalse(consent.exists, "拒绝后同意页没有关闭")
        // 反向钉住上面那条 `exists == false`：主按钮本来就在这一页上，不是因为页面没加载出来才找不到。
        XCTAssertTrue(primary.waitForExistence(timeout: 10), "拒绝后订单页的主按钮没有回到读屏树里")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// #456：陪跑员出发后失联、单被系统转走（`ORDER_VOLUNTEER_LOST` + `REMATCHING`）⇒ 订单页自己关掉、回到首页，
    /// 横幅说的是后端那句，首页的「当前订单」也不在了。单测只钉得住 `didLoseOrder` 置位，关页这一步只有这里看得见。
    @MainActor
    func testVolunteerOrderPageLeavesWhenTheOrderIsTakenAway() {
        let app = launchVolunteerHome(
            seedOrderStatus: "DRIVER_EN_ROUTE",
            available: false,
            extraEnvironment: ["AIDRUN_UI_TEST_VOLUNTEER_LOST_AFTER_SECONDS": "35"]
        )
        let primary = app.buttons["volunteerOrderFlowPrimaryButton"].firstMatch
        let card = app.descendants(matching: .any)["volunteerHomeCurrentOrderCard"].firstMatch
        // 出发态的单可能在启动时自动打开，也可能要从首页「当前订单」点进去 —— 两种都接住。
        if !primary.waitForExistence(timeout: 12) {
            for _ in 0..<4 where !card.isHittable { app.swipeUp() }
            XCTAssertTrue(card.waitForExistence(timeout: 10), "首页没有当前订单卡")
            card.tap()
        }
        XCTAssertTrue(primary.waitForExistence(timeout: 10), "前提：出发态的订单页没打开")

        let banner = app.descendants(matching: .any)["realtimeForegroundNotification"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "失联事件没有出横幅")
        XCTAssertTrue(banner.label.contains("转给其他志愿者"), "横幅不是后端那句：\(banner.label)")

        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: primary)
        wait(for: [gone], timeout: 10)
        // 等一轮首页刷新：被转走的单不能又被自动打开、或作为当前订单回来。
        Thread.sleep(forTimeInterval: 6)
        XCTAssertFalse(primary.exists, "订单页关掉之后又回来了")
        for _ in 0..<3 { app.swipeDown() }
        XCTAssertFalse(card.exists, "首页的当前订单还在")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// #420：接单开关开着 + 出发态的单 + 本机没有同意 ⇒ 「自动恢复待命」与「同行态」要问同一件事，
    /// 界面上任何时刻只许有一张同意页；在那一张上拒绝之后，两处都算答过，不再出现第二张。
    ///
    /// 2026-10-15 真机首跑上一条用例时用的是 `available: true`：拒绝最上面那张后它收起，
    /// 露出底下一模一样的另一张 —— 「点了先不同意，页面重绘回顶部、同意页还在」。
    @MainActor
    func testVolunteerStandbyAndEscortStateAskTrackConsentOnlyOnce() {
        let app = launchVolunteerHome(
            seedOrderStatus: "DRIVER_EN_ROUTE",
            available: true,
            extraEnvironment: [
                "AIDRUN_UI_TEST_FORCE_LOCATION_TRACK_CONSENT": "1",
                "AIDRUN_UI_TEST_MOCK_ESCORT_SESSION": "1",
            ]
        )
        let consents = app.descendants(matching: .any).matching(identifier: "volunteerLocationTrackConsentView")
        let consent = consents.firstMatch
        XCTAssertTrue(consent.waitForExistence(timeout: 25), "进入出发态时没有盖上位置轨迹同意页")
        // 等满一段、反复数：首页那张靠接单摘要触发，可能比同行态那张晚到几秒再叠上来。
        for _ in 0..<8 {
            XCTAssertEqual(consents.count, 1, "同一个问题叠了两张同意页")
            Thread.sleep(forTimeInterval: 1)
        }

        // 两个按钮在长文案下面、屏幕之外，`tap()` 不会替这一页滚动（#414 首跑点空了）。
        let decline = app.buttons["volunteerLocationTrackConsentDeclineButton"].firstMatch
        for _ in 0..<6 where !decline.isHittable { consent.swipeUp() }
        XCTAssertTrue(decline.isHittable, "滚到底了「先不同意」仍点不到")
        decline.tap()

        let banner = app.descendants(matching: .any)["liveEscortHealthBanner"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "拒绝后根视图没有出现同行位置横幅")
        XCTAssertTrue(banner.label.contains("没有共享位置"), "横幅说的不是同行态拒绝的后果：\(banner.label)")
        // 拒绝之后同样等满一段：接单摘要每拍刷新一次，追问会在下一拍冒出来。
        for _ in 0..<8 {
            XCTAssertEqual(consents.count, 0, "答过一次之后同意页又出现了")
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: - 静态审计抓不到的语义要求

    /// `AGENTS.md`：盲人端关键主按钮高度 ≥ 64pt。
    /// audit 查不到这个 —— 一个 20pt 高但有完整 label 的按钮能通过全部静态检查。
    @MainActor
    func testBlindRunnerPrimaryButtonMeetsMinimumTouchTarget() throws {
        let app = launchBlindHome()
        let start = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))

        XCTAssertGreaterThanOrEqual(
            start.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "盲人端主按钮实测 \(start.frame.height)pt，低于硬性要求的 \(Self.minimumBlindPrimaryButtonHeight)pt"
        )
    }

    /// `AGENTS.md`：每个关键盲人页面必须有「重复当前状态」。
    /// 它不冗余 —— 系统 Speak Screen 读不到一次性的 announcement，没有这个按钮，
    /// 盲人错过一次播报就再也拿不回来。
    ///
    /// 🔄 **2026-09-16 起它是问候行右侧的一枚图标按钮**（项目负责人拍板），
    /// 不再是内容列里的全宽次级按钮。用例因此加了两条断言：
    ///
    /// 1. **必须是可见的按钮，而不是 accessibility custom action。** 后者是这次改版里
    ///    被否掉的候选方案，而它的两条硬伤恰好都逃得过一条只查「存不存在」的断言：
    ///    不开读屏的低视力用户够不到，且 `XCUIElement.tap()` 注入的是物理触摸、
    ///    **不经过 accessibility action**（记忆 `xcuitest-cannot-invoke-accessibility-actions`）
    ///    —— 真做成 custom action，`waitForExistence` 会通过而 `isHittable` 不会。
    /// 2. **64pt 触达 + 不滚动即可达。** 它在问候行上，本就该在首屏。
    @MainActor
    func testBlindRunnerHomeOffersRepeatCurrentStatus() throws {
        let app = launchBlindHome()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
                .waitForExistence(timeout: 20)
        )

        let repeatControl = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "重复当前状态"))
            .firstMatch
        XCTAssertTrue(
            repeatControl.waitForExistence(timeout: 10),
            "盲人首页缺少「重复当前状态」。可以降视觉权重，但不能删。"
        )

        // 见上面第 1 条：这一句是「可见按钮」与「custom action」的分界线。
        XCTAssertTrue(
            repeatControl.isHittable,
            "「重复当前状态」在无障碍树里但按不到 —— 做成 accessibility custom action 了？"
                + "那样不开读屏的低视力用户够不到它。"
        )
        XCTAssertGreaterThanOrEqual(
            repeatControl.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "「重复当前状态」只有 \(repeatControl.frame.height)pt，低于盲人端 64pt 触达下限"
        )

        // 不滚动即可达：它在问候行上，落在首屏之外只可能是布局出了问题。
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "底部标签栏不在，遮挡判据没有参照物")
        XCTAssertLessThanOrEqual(
            repeatControl.frame.maxY,
            tabBar.frame.minY,
            "「重复当前状态」下沿 \(repeatControl.frame.maxY) 越过了标签栏上沿 \(tabBar.frame.minY)"
        )
    }

    /// 首页最大的那一块必须是**即将开始的那一单**，没有订单时才轮到预约入口。
    ///
    /// 🔄 **2026-09-16 换了被守的对象，守的是同一个用户需求。** 原用例叫
    /// `testBlindRunnerPrimaryButtonDominatesTheScreen`，断言「开始约跑」占屏 ≥25%
    /// （`docs/research/blind-ui-visual-benchmark-20260808.md` §1，对标 Be My Eyes 的
    /// `Call a volunteer` 占内容区约 75%）。那个 280pt 按钮已按设计稿
    /// `design-reference/order-flow/screens/01-home.png` 删除。
    ///
    /// **设计稿反转的不是「主操作要大」，是「谁才是主操作」**：视障用户打开 App 第一句
    /// 该听到、第一眼该看到的是最重要的**信息**（下一次陪跑），不是下单这个**动作**。
    /// 所以阈值从「按钮占屏 ≥25%」改成「有订单时订单卡比预约块高」+「预约块本身不许
    /// 被缩回次级按钮那一档」。后半句保留了原用例真正防的东西 ——
    /// 它此前和「重复当前状态」同高时全绿，而用户看到的是「约跑的按钮还是小」。
    ///
    /// ⚠️ 阈值刻意不写成固定的占屏比：这一屏在 iPad 上高 820、在 iPhone SE 上高 667，
    /// 而订单卡的高度由内容（52pt 大字 + 几行文字）决定、随 Dynamic Type 长。
    /// 比**两块之间的相对大小**在所有设备与所有字号下都成立，比固定比例稳。
    /// 记忆 `verified-on-one-device-is-not-verified` 记着原用例在 iPad 上长红
    /// （23.7% < 25%）—— 固定占屏比就是那条长红的来源。
    @MainActor
    func testBlindRunnerHomeGivesTheLargestBlockToTheUpcomingOrder() throws {
        let app = launchBlindHome(emptyOrders: false)
        let card = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20), "有订单的盲人首页没起来")

        let booking = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(booking.waitForExistence(timeout: 10), "首页缺少预约入口")

        XCTAssertGreaterThan(
            card.frame.height,
            booking.frame.height,
            """
            订单卡实测 \(card.frame.height)pt，不高于预约块 \(booking.frame.height)pt。
            首页最大的位置必须留给即将开始的那一单 —— 打开 App 第一眼该看到的是最重要的
            信息，不是下单这个动作。要改这条先看 design-reference/order-flow/screens/01-home.png。
            """
        )

        // 预约块自己也不许被缩回次级按钮那一档（原用例真正防的就是这件事）。
        // 判据用「明显高于 64pt 触达下限」而不是占屏比：它在设计稿里是 56pt 加号圆 +
        // 两行文字 + 上下各 22pt 内边距，默认字号下约 100pt。
        XCTAssertGreaterThan(
            booking.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            """
            预约块只有 \(booking.frame.height)pt，等于缩回了 64pt 触达下限那一档。
            它是无订单时这一屏唯一的主操作，低视力用户要能一眼看到。
            """
        )
    }


    // MARK: - 首屏可达性

    /// 无订单首页不得出现「问一句」，且「重复当前状态」必须**不滚动**就够得着。
    ///
    /// 两笔改动叠在一起造出过这个缺陷：`925e78c` 把「开始约跑」放大到 280pt，
    /// 当天晚些的 `03f3e40` 又在它后面无条件追加了「问一句」，于是 64 + 24 的一行把
    /// 「重复当前状态」整个顶进底部 SOS 条后面。
    ///
    /// 🔄 **2026-09-16 改版后这条用例换了被守的对象，但守的是同一件事。**
    /// 首页收成「问候 + 订单卡 + 预约块」三块：「问一句」「重复当前状态」都不在首页了
    /// （前者进求助与安全中心，后者按项目负责人拍板也进那个弹层），底部常驻求助条移到
    /// 「我的」tab。于是屏幕底部的固定条从求助条变成了**标签栏**，而不变式没变：
    /// **这一屏唯一的主操作不许被底部那条固定条永久盖住。**
    ///
    /// 判据仍用 `frame` 边界而不是 `isHittable` —— 后者只判中心点，
    /// 上半截被盖住时它照样是 `true`（同 `testBlindOrderStatusKeepsEmergencyReachableWithoutScrolling`）。
    @MainActor
    func testBlindHomeWithoutAnOrderKeepsTheBookingEntryClearOfTheTabBar() throws {
        let app = launchBlindHome()
        let booking = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(
            booking.waitForExistence(timeout: 20),
            "盲人首页没起来，后面的断言没有意义"
        )

        // 无订单时深蓝订单卡整块不渲染，预约块自然落到它的位置 —— 这条断言钉的是
        // 「不渲染」而不是「渲染成一张空卡」：空卡对读屏用户是一个念不出内容的元素。
        XCTAssertFalse(
            app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch.exists,
            "无订单首页出现了深蓝订单卡 —— 它没有内容可展示，只会多一次划动"
        )

        XCTAssertGreaterThanOrEqual(
            booking.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "预约入口只有 \(booking.frame.height)pt，低于盲人端 64pt 触达下限"
        )

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "底部标签栏不在，遮挡判据没有参照物")
        XCTAssertLessThanOrEqual(
            booking.frame.maxY,
            tabBar.frame.minY,
            """
            预约入口下沿 \(booking.frame.maxY) 越过了标签栏上沿 \(tabBar.frame.minY)，\
            被盖住了 \(booking.frame.maxY - tabBar.frame.minY)pt。\
            首页在问候和它之间又多了一块的话，先想清楚这一块值不值得把主操作顶下去。
            """
        )
    }

    /// 三个 tab 都必须在，且标签可读。
    ///
    /// 单独一条而不是并进上面：**这是本仓库第一个 `TabView`**（改版前全仓命中 0 处），
    /// 而根导航换掉之后「有没有起来」和「起来了但少一个 tab」是两种不同的失败。
    @MainActor
    func testBlindRunnerTabBarOffersHomeHistoryAndProfile() throws {
        let app = launchBlindHome()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
                .waitForExistence(timeout: 20),
            "盲人首页没起来"
        )

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "底部标签栏不在")
        for title in ["首页", "星火", "记录", "我的"] {
            XCTAssertTrue(
                tabBar.buttons[title].exists,
                "标签栏缺少「\(title)」—— 改版后历史订单与设置只有这一条路可走"
            )
        }

        // 「我的」不放紧急入口：#605 放进列表的那一行，负责人 2026-11-05 决定整行删掉（#711）。
        // 求助走标签栏容器上的 Magic Tap（`testSOSGestureFromAnotherTabReachesTheLockedConfirmation` 守着）。
        tabBar.buttons["我的"].tap()
        XCTAssertTrue(app.buttons["blindAccountCardEntry"].firstMatch.waitForExistence(timeout: 10), "「我的」没有加载出来")
        XCTAssertFalse(
            app.descendants(matching: .any)["blindProfileEmergencyRow"].firstMatch.exists,
            "「我的」又出现了紧急入口 —— 负责人 2026-11-05 决定不放（#711）"
        )
    }

    // MARK: - 陪跑员让跑者手机响铃（OpenSpec `runner-receives-volunteer-actions`）

    /// 响铃遮罩盖住整屏：背后的标签栏对读屏消失，点一下就停，停了标签栏回来。
    /// ⚠️ 这条用例跑的时候手机**真的会响** —— 声音大小与循环只能人耳判断，断言管不到。
    @MainActor
    func testRunnerRingOverlayHidesTheTabsAndStopsOnTap() throws {
        let app = launchBlindHome(extraEnvironment: ["AIDRUN_UI_TEST_RUNNER_RING": "1"], tapsAfterLaunch: false)
        let overlay = runnerRingOverlay(app)
        XCTAssertTrue(overlay.waitForExistence(timeout: 20), "注入了 RUNNER_RING，遮罩没出来")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "遮罩期间标签栏还在读屏树里 —— 读屏用户会划到背后去")

        overlay.tap()
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 5), "点了遮罩，响铃没停")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5), "停铃后标签栏没回来")
    }

    /// 响铃遮罩，按 identifier 查。09-27 曾临时改按 label：`ContentView` 的 `rootRoute.blindHome`
    /// 当时没配 `.contain`，把遮罩的 id 覆盖成了 `rootRoute.blindHome`（#239，记忆
    /// `accessibility-identifier-overwrites-children`）。这条 helper 现在也是那处修法的回归探针 ——
    /// 路由根的 `.contain` 被删掉，两条响铃用例会在第一条断言上红。
    private func runnerRingOverlay(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["runnerRingOverlay"].firstMatch
    }

    /// 不碰它也会在 `until`（注入的是 10 秒后）自己停。
    @MainActor
    func testRunnerRingOverlayEndsOnItsOwnAtUntil() throws {
        let app = launchBlindHome(extraEnvironment: ["AIDRUN_UI_TEST_RUNNER_RING": "1"], tapsAfterLaunch: false)
        let overlay = runnerRingOverlay(app)
        XCTAssertTrue(overlay.waitForExistence(timeout: 20), "注入了 RUNNER_RING，遮罩没出来")
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 20), "过了 until 还在响")
    }

    /// 陪跑中走散（`RUNNER_RING_LOST`，#565）：同一张遮罩，话换成「请原地停下」。
    /// 落到横幅的旧实现在第一条断言上红（遮罩根本不出来）。
    @MainActor
    func testLostRunnerRingOverlaySaysStopWhereYouAre() throws {
        let app = launchBlindHome(extraEnvironment: ["AIDRUN_UI_TEST_RUNNER_RING": "lost"], tapsAfterLaunch: false)
        let overlay = runnerRingOverlay(app)
        XCTAssertTrue(overlay.waitForExistence(timeout: 20), "注入了 RUNNER_RING_LOST，遮罩没出来")
        XCTAssertTrue(overlay.label.hasPrefix("你的陪跑员在找你，请原地停下"), overlay.label)
        XCTAssertFalse(overlay.label.contains("到了"), "走散时念「陪跑员到了」是错的：\(overlay.label)")

        overlay.tap()
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 5), "点了遮罩，响铃没停")
    }

    // MARK: - 记录 tab（OpenSpec `add-run-record-history-tab`）

    /// 记录页要拍的数据：Mock 的已完成单 #2（约 25 小时前，月初在上个月，`openRecordsTab` 会翻过去，#639）+ 一张已取消单。
    static let recordsSeed = ["AIDRUN_UI_TEST_SEED_HISTORY": "1"]

    /// 返回往前翻了几个月（0 = 那张单在本月）。
    @MainActor @discardableResult
    func openRecordsTab(_ app: XCUIApplication, title: String) -> Int {
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "底部标签栏不在")
        tabBar.buttons["记录"].tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 15), "「记录」tab 没到\(title)")
        let summary = app.descendants(matching: .any)["runRecordHistorySummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "月度汇总没出来 —— monthlyRecords 没接上")
        return app.showRunRecordMonthWithRecords()
    }

    @MainActor
    func testRunnerRecordsTabShowsMonthAndUnfinishedGroupAndPassesAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome(emptyOrders: false, extraEnvironment: Self.recordsSeed)
        let stepsBack = openRecordsTab(app, title: "跑步记录")

        let summary = app.descendants(matching: .any)["runRecordHistorySummary"].firstMatch
        XCTAssertTrue(summary.label.contains("跑了 1 次"), "跑者汇总句：\(summary.label)")
        XCTAssertTrue(app.buttons["runRecordHistoryPreviousMonth"].exists, "上个月入口不在")
        XCTAssertEqual(app.buttons["runRecordHistoryNextMonth"].exists, stepsBack > 0, "只有本月不给下个月")
        // `List` 不渲染屏幕外的行（AGENTS.md：断言前先滚动）。
        let unfinished = app.staticTexts["未完成的预约"]
        for _ in 0..<3 where !unfinished.exists { app.swipeUp() }
        XCTAssertTrue(unfinished.exists, "已取消的单没收进「未完成的预约」")
        try audit(app)
    }

    @MainActor
    func testVolunteerRecordsTabShowsMonthAndUnfinishedGroupAndPassesAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchVolunteerHome(extraEnvironment: Self.recordsSeed)
        openRecordsTab(app, title: "陪跑记录")

        let summary = app.descendants(matching: .any)["runRecordHistorySummary"].firstMatch
        XCTAssertTrue(summary.label.contains("陪跑 1 次"), "陪跑员汇总句：\(summary.label)")
        XCTAssertFalse(summary.label.contains("*"), "读屏不该念掩码星号：\(summary.label)")
        // `List` 不渲染屏幕外的行（AGENTS.md：断言前先滚动）。
        let unfinished = app.staticTexts["未完成的预约"]
        for _ in 0..<3 where !unfinished.exists { app.swipeUp() }
        XCTAssertTrue(unfinished.exists, "已取消的单没收进「未完成的预约」")
        try audit(app)
    }

    // MARK: 陪跑员跑后详情（阶段 4）

    @MainActor
    func openVolunteerRunRecordDetail(_ app: XCUIApplication) {
        openRecordsTab(app, title: "陪跑记录")
        // 行不再写陪的是谁（#823）：读屏句是「日期，地点，X 公里」。
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "月", "公里")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "没有可点的陪跑记录")
        row.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["runRecordDistance"].firstMatch.waitForExistence(timeout: 15),
            "跑后详情没加载出来 —— record(orderId:) 没接上"
        )
    }

    /// 地图一段整体描述、距离、志愿服务行（D5 无「待确认」）、分段可点、时间轴末尾的求助行；整页过审计。
    @MainActor
    func testVolunteerRunRecordDetailShowsTheCardAndPassesAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchVolunteerHome(extraEnvironment: Self.recordsSeed)
        openVolunteerRunRecordDetail(app)

        // 审计只在页顶做（七项全开）。滚动之后总有一行压在半透明导航栏 / Home 条下面，
        // 2026-09-24 两轮真机都被判 Contrast failed（「配速」y=38、「23:15–23:38」y≈0）——
        // 那是采样区被栏盖住，不是配色（textPrimary / textSecondary 压白 ≥ 7:1）。
        // 守卫 a11y-audit-types 不许减审计项，所以下半页靠最大字号截图目检。
        try audit(app)
        let map = app.descendants(matching: .any)["runRecordMapDescription"].firstMatch
        XCTAssertTrue(map.exists, "地图的整体描述不在")
        XCTAssertTrue(map.label.contains("路线地图"), "地图描述：\(map.label)")
        // 原型 data-vo：颜色的意思与最快的一公里（阶段 7 补）。
        XCTAssertTrue(map.label.contains("颜色表示配速，蓝色快，黄色慢"), "地图描述：\(map.label)")
        XCTAssertTrue(map.label.contains("第2公里最快"), "地图描述：\(map.label)")
        XCTAssertTrue(app.descendants(matching: .any)["runRecordDistance"].firstMatch.label.contains("3.2 公里"))
        let service = app.descendants(matching: .any)["runRecordServiceRow"].firstMatch
        XCTAssertTrue(service.exists, "志愿服务行不在")
        XCTAssertFalse(service.label.contains("确认"), "D5：不出现「待确认」，实际：\(service.label)")

        let split = app.buttons["runRecordSplit-2"]
        for _ in 0..<4 where !split.isHittable { app.swipeUp() }
        XCTAssertTrue(split.label.contains("每公里5分48秒"), "分段读屏要念成「每公里…」：\(split.label)")
        XCTAssertTrue(split.label.contains("最快"))
        split.tap()
        XCTAssertTrue(map.waitForExistence(timeout: 5) && map.isHittable, "点分段后应滚回顶部的地图")

        let sos = app.descendants(matching: .any)["runRecordSOSLine"].firstMatch
        for _ in 0..<8 where !sos.isHittable { app.swipeUp() }
        XCTAssertTrue(sos.label.contains("全程没有触发紧急求助"), "求助行：\(sos.label)")
    }

    @MainActor
    func testVolunteerRunRecordDetailScreenshotsInLightDarkAndLargestText() throws {
        let variants: [(name: String, environment: [String: String], arguments: [String])] = [
            ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
            ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
            ("ax-xxxl", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        // 截图要看的正是本阶段改的高德桥接层（渐变、描边、标注），所以打开真地图 ——
        // 本机 `LocalConfig.xcconfig` 带 key，`launchVolunteerHome` 默认的占位图在这里要覆盖掉。
        // 审计用例仍用占位图（记忆 ui-test-defaults-verify-the-degraded-path）。
        let realMap = ["AIDRUN_UI_TEST_DISABLE_MAP": "0"]
        for variant in variants {
            let app = launchVolunteerHome(
                extraEnvironment: Self.recordsSeed.merging(variant.environment) { _, new in new }.merging(realMap) { _, new in new },
                extraArguments: variant.arguments
            )
            openVolunteerRunRecordDetail(app)
            sleep(3) // 等底图瓦片下完，不然截到的是灰底。
            // 大字号下一屏装得少，多截几张才看得到分段和时间轴。
            let pages = variant.name == "ax-xxxl" ? 8 : 4
            for page in 1...pages {
                attachScreenshot(app, name: "run-record-detail-\(variant.name)-\(page)")
                app.swipeUp()
            }
            // 点一行分段：地图上那一公里加黄带和气泡，页面滚回顶部（高亮带要压在配速线下面）。
            let split = app.buttons["runRecordSplit-2"]
            for _ in 0..<4 where !split.isHittable { app.swipeDown() }
            if split.isHittable {
                split.tap()
                sleep(2)
                attachScreenshot(app, name: "run-record-detail-\(variant.name)-highlight")
            }
            app.terminate()
        }
    }

    // MARK: 陪跑员首页「我的预约」卡（#463）

    /// 首页预约卡的前后对比图：亮 / 暗、默认字号 / 最大字号，各截卡片本身与「我去不了」的确认层。
    /// 种子订单 `earliestDepartureAt` 在 90 分钟后，所以截到的是「确认我还会去」锁着、带时刻小字的样子。
    /// 末尾断言两枚按钮都够 64pt（#463 要求；改前的「我去不了」是 52pt）。
    @MainActor
    func testVolunteerScheduledCardScreenshotsInLightDarkAndLargestText() throws {
        let variants: [(name: String, environment: [String: String], arguments: [String])] = [
            ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
            ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
            ("ax5-light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
            ("ax5-dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        for variant in variants {
            let app = launchVolunteerHome(
                seedOrderStatus: "SCHEDULED_CONFIRMED",
                extraEnvironment: variant.environment.merging(
                    ["AIDRUN_UI_TEST_SEED_EARLIEST_DEPARTURE_MINUTES": "90"]
                ) { _, new in new },
                extraArguments: variant.arguments
            )
            // 种子单的开跑时间已过，启动时会先自动进订单页（三岔路），退回首页才看得到预约区块。
            let orderPage = app.descendants(matching: .any)["volunteerOrderFlowStatusCard"].firstMatch
            if orderPage.waitForExistence(timeout: 20) {
                let back = app.buttons["返回"].firstMatch
                if back.exists { back.tap() } else { app.navigationBars.firstMatch.buttons.firstMatch.tap() }
            }
            let confirm = app.buttons["volunteerScheduledConfirm-1"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 20), "\(variant.name)：首页没有预约卡")
            for _ in 0..<8 where !confirm.isHittable { app.swipeUp() }
            let release = app.buttons["volunteerScheduledRelease-1"].firstMatch
            for _ in 0..<4 where !release.isHittable { app.swipeUp() }
            sleep(1)
            attachScreenshot(app, name: "scheduled-card-\(variant.name)")

            let confirmHeight = confirm.frame.height
            let releaseHeight = release.frame.height
            release.tap()
            sleep(2)
            attachScreenshot(app, name: "scheduled-card-release-confirm-\(variant.name)")
            // 确认层的默认动作必须够得到：最大字号下半屏弹层曾把它挤到下沿外（#463）。
            let keep = app.buttons["volunteerCancelSheetKeep"].firstMatch
            XCTAssertTrue(keep.waitForExistence(timeout: 5), "\(variant.name)：「我去不了」没弹出确认层")
            for _ in 0..<4 where !keep.isHittable { app.swipeUp() }
            let keepReachable = keep.isHittable
            attachScreenshot(app, name: "scheduled-card-release-keep-\(variant.name)")
            app.terminate()
            XCTAssertTrue(keepReachable, "\(variant.name)：「保留这次陪跑」够不到")

            XCTAssertGreaterThanOrEqual(confirmHeight, 63.99, "\(variant.name)：「确认我还会去」只有 \(confirmHeight)pt")
            XCTAssertGreaterThanOrEqual(releaseHeight, 63.99, "\(variant.name)：「我去不了」只有 \(releaseHeight)pt")
        }
    }

    // MARK: 视障跑者跑后详情（阶段 5）

    @MainActor
    func openRunnerRunRecordDetail(_ app: XCUIApplication) -> XCUIElement {
        openRecordsTab(app, title: "跑步记录")
        // 行不再写和谁一起跑（#823）：读屏句是「日期，地点，X 公里」。
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "月", "公里")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "没有可点的跑步记录")
        row.tap()
        let header = app.descendants(matching: .any)["runnerRunRecordHeader"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 15), "跑者跑后详情没加载出来 —— 记录 tab 的行没接到新页")
        return header
    }

    /// 头部一句话、「听这次跑步」在导航栏里、不出现 `6'15"`、分段一行一句、不再有 D6 累计陪跑（#823）；
    /// 审计只在页顶做（理由同陪跑员页）；路线之后是「陪跑员」一节，点进去是搭档详情页，举报在那里（#831）。
    @MainActor
    func testRunnerRunRecordDetailPutsListenRightAfterTheHeaderAndPassesAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome(emptyOrders: false, extraEnvironment: Self.recordsSeed)
        let header = openRunnerRunRecordDetail(app)
        try audit(app)

        XCTAssertTrue(header.label.contains("3.2 公里"), "头部：\(header.label)")
        XCTAssertTrue(header.label.contains("平均每公里6分14秒"), "配速要念成「每公里…」：\(header.label)")
        XCTAssertTrue(header.label.contains("比上次多跑 0.3 公里"), "comparison 只给跑者：\(header.label)")
        XCTAssertFalse(header.label.contains("*"), "读屏不念掩码星号：\(header.label)")

        // VoiceOver 关着（UI 用例都是关着的）：「听这次跑步」在导航栏右侧，和返回键同一行、同样式（#830）。
        // 可点区是系统大小（约 44pt），比 64pt 规定小：负责人 2026-11-07 接受，所以这里不再断言 64pt。
        // VoiceOver 开着时它是紧跟头部的读屏元素（§7 头部右划一次到「听」），UI 用例开不了 VoiceOver，靠真机手验。
        let listen = app.navigationBars.buttons["runnerRunRecordListen"]
        XCTAssertTrue(listen.exists, "「听这次跑步」应在导航栏里")

        // 声音路线 11-07 第二轮整个去掉（音调像防空警报）。
        XCTAssertFalse(app.buttons["runnerRunRecordSoundRoute"].exists, "声音路线圆钮应已去掉")

        listen.tap()
        XCTAssertEqual(listen.label, "停止讲述")
        // 讲述只出声，不再显示文字稿（负责人 11-07 第二轮第 1 条）。
        XCTAssertFalse(
            app.descendants(matching: .any)["runnerRunRecordTranscript"].firstMatch.waitForExistence(timeout: 2),
            "点了「听这次跑步」不应再出现文字稿"
        )
        listen.tap()
        XCTAssertEqual(listen.label, "听这次跑步", "再点一次停止")

        let split = app.descendants(matching: .any)["runnerRunRecordSplit-2"].firstMatch
        for _ in 0..<6 where !split.isHittable { app.swipeUp() }
        XCTAssertTrue(split.label.hasPrefix("第2公里，5分48秒，本次最快，步频每分钟167步，累计用时"), split.label)

        // #831：不再有「订单详情与评价」一行，举报 / 不再匹配不露在这一页，收进这个人的页面。
        let volunteerRow = app.buttons["runnerRunRecordVolunteerRow"]
        for _ in 0..<8 where !volunteerRow.isHittable { app.swipeUp() }
        XCTAssertFalse(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "累计陪跑")).firstMatch.exists,
            "D6 的「累计陪跑」11-07 收回（不写和谁一起跑）"
        )
        XCTAssertFalse(app.buttons["runnerRunRecordOrderLink"].exists, "「订单详情与评价」一行应已去掉")
        XCTAssertFalse(app.buttons["counterpartBlockButton"].exists, "「不再匹配此人」不该露在跑步详情里")
        XCTAssertTrue(volunteerRow.isHittable, "「陪跑员」一节不在")
        XCTAssertFalse(volunteerRow.label.contains("*"), "读屏不念掩码星号：\(volunteerRow.label)")
        volunteerRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindPartnerDetailView"].firstMatch.waitForExistence(timeout: 10),
            "点「陪跑员」那一行要进这个人的页面"
        )
        let report = app.buttons["counterpartReportButton"]
        for _ in 0..<4 where !report.isHittable { app.swipeUp() }
        XCTAssertTrue(report.isHittable, "这个人的页面里要有「举报」")
    }

    @MainActor
    func testRunnerRunRecordDetailScreenshotsInLightDarkAndLargestText() throws {
        let variants: [(name: String, environment: [String: String], arguments: [String])] = [
            ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
            ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
            ("ax-xxxl", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        // 真地图（理由同陪跑员页）。UI 测试里 VoiceOver 关着 ⇒ 地图在页顶，这正是低视力用户看到的那一版。
        let realMap = ["AIDRUN_UI_TEST_DISABLE_MAP": "0"]
        for variant in variants {
            let app = launchBlindHome(
                emptyOrders: false,
                extraEnvironment: Self.recordsSeed.merging(variant.environment) { _, new in new }.merging(realMap) { _, new in new },
                extraArguments: variant.arguments
            )
            _ = openRunnerRunRecordDetail(app)
            sleep(3) // 等底图瓦片下完。
            attachScreenshot(app, name: "runner-run-record-\(variant.name)-0-top")
            let pages = variant.name == "ax-xxxl" ? 12 : 5
            for page in 1...pages {
                app.swipeUp()
                attachScreenshot(app, name: "runner-run-record-\(variant.name)-\(page)")
            }
            app.terminate()
        }
    }

    // MARK: 先通个电话 · 见面安排单（#433 陪跑员端）

    /// V1 主按钮「填写见面安排」→ V2 一个字不改、点一下就能提交（「按原约定提交跑者确认」）→
    /// V3「等待跑者确认」：底部只有「修改见面安排」，「不合适」在顶栏「···」（2026-11-25）。
    /// 主路径就是这一条：陪跑员单手操作，提交本身就是他的「合适」。
    @MainActor
    func testVolunteerIntroCallSubmitsTheMeetupPlanAndWaitsForTheRunner() throws {
        let app = launchVolunteerHome(seedOrderStatus: "PENDING_INTRO_CALL")
        let header = app.descendants(matching: .any)["volunteerIntroCallHeader"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 25), "有通话中的单时冷启动没有自动进通话页")
        XCTAssertTrue(header.label.contains("等待跑者") && header.label.contains("来电"), "V1 标题不对：\(header.label)")

        let fill = app.buttons["volunteerOrderFlowPrimaryButton"].firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 10))
        XCTAssertEqual(fill.label, "填写见面安排")
        fill.tap()

        let submit = app.buttons["volunteerMeetupPlanSubmitButton"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "没有打开见面安排表单")
        XCTAssertEqual(submit.label, "按原约定提交跑者确认", "一项没改时主按钮要说按原约定")
        XCTAssertTrue(submit.isHittable, "主按钮被挡住了")
        XCTAssertGreaterThanOrEqual(submit.frame.height, 44)
        let editTime = app.buttons["volunteerMeetupPlanEditTimeButton"].firstMatch
        XCTAssertTrue(editTime.exists)
        XCTAssertGreaterThanOrEqual(editTime.frame.height, 44, "「修改」触达不足 44pt")
        submit.tap()

        let edit = app.buttons["volunteerIntroCallEditPlanButton"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "提交后没有进「等待跑者确认」")
        XCTAssertTrue(header.label.contains("确认"), "V3 标题不对：\(header.label)")
        XCTAssertFalse(app.buttons["volunteerOrderFlowPrimaryButton"].exists, "V3 此刻没有该陪跑员做的主动作，不放黄色主按钮")
        app.descendants(matching: .any)["volunteerOrderNavMoreMenu"].firstMatch.tap()
        XCTAssertTrue(app.buttons["volunteerIntroCallDeclineButton"].waitForExistence(timeout: 5), "V3「···」里没有「不合适」")
        XCTAssertFalse(app.buttons["volunteerIntroCallUnreachableButton"].exists, "提交过安排单 = 电话打通了，不再给「未接到来电」")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap() // 点菜单外收起

        // 修改前先提示需跑者重新确认。
        edit.tap()
        XCTAssertTrue(app.alerts["修改后需跑者重新确认"].waitForExistence(timeout: 5), "修改前没有提示需重新确认")
    }

    // MARK: 跑后留言（阶段 6）

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 10) {
        for _ in 0..<swipes where !element.isHittable { app.swipeUp() }
    }

    /// 陪跑员：空白不发（看得见原因）→ 快捷短语填进输入框 → 发出去、出现在列表、确认句不说「打开时会听到」。
    /// 跑者（Mock 默认带一条陪跑员留言）：「X的留言」一节在，「朗读留言」能开能停，没有回复按钮。
    @MainActor
    func testVolunteerSendsAMessageAndRunnerCanReadMessagesAloud() throws {
        let app = launchVolunteerHome(extraEnvironment: Self.recordsSeed)
        openVolunteerRunRecordDetail(app)
        let send = app.buttons["runRecordMessageSend"]
        scrollTo(send, in: app)
        XCTAssertTrue(send.isHittable, "发送按钮不在")
        send.tap()
        let failed = app.descendants(matching: .any)["runRecordMessageFailed"].firstMatch
        XCTAssertTrue(failed.waitForExistence(timeout: 5), "空白留言要说明原因")
        XCTAssertEqual(failed.label, "先写一句话再发送。")

        let phrase = app.buttons["快捷短语：节奏很稳"]
        scrollTo(phrase, in: app)
        phrase.tap()
        let field = app.descendants(matching: .any)["runRecordMessageField"].firstMatch
        XCTAssertEqual(field.value as? String, "节奏很稳。", "快捷短语要填进输入框")
        scrollTo(send, in: app)
        send.tap()
        let sent = app.descendants(matching: .any)["runRecordMessageSent"].firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 10), "发送成功要有确认句")
        // 姓名随 Mock 数据走，这里只钉句式和「读屏不念星号」。
        XCTAssertTrue(sent.label.hasPrefix("已发送。") && sent.label.hasSuffix("在这条跑步记录里可以听到这句话。"), sent.label)
        XCTAssertFalse(sent.label.contains("*"), sent.label)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "我说：节奏很稳。")).firstMatch.exists,
            "发出去的留言要出现在列表里"
        )
        app.terminate()

        let runner = launchBlindHome(emptyOrders: false, extraEnvironment: Self.recordsSeed)
        _ = openRunnerRunRecordDetail(runner)
        // 「朗读留言」11-07 改成留言上的读屏自定义操作（#823）。XCUITest 调不了自定义操作
        // （记忆 xcuitest-cannot-invoke-accessibility-actions），这里只钉留言一节在、标题不念星号。
        let messages = runner.descendants(matching: .any)["runnerRunRecordMessages"].firstMatch
        scrollTo(messages, in: runner)
        XCTAssertTrue(messages.exists, "留言一节不在")
        let title = runner.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", "的留言")).firstMatch
        XCTAssertTrue(title.exists, "留言一节的标题不在")
        XCTAssertFalse(title.label.contains("*"), "读屏不念星号：\(title.label)")
        XCTAssertFalse(
            runner.buttons.matching(NSPredicate(format: "label CONTAINS %@", "回复")).firstMatch.exists,
            "P0 没有回复按钮（负责人 2026-09-25）"
        )
        XCTAssertFalse(runner.buttons["runnerRunRecordReadMessages"].exists, "「朗读留言」大按钮已去掉")
    }

    @MainActor
    func testRunRecordMessagesScreenshotsInLightDarkAndLargestText() throws {
        let variants: [(name: String, environment: [String: String], arguments: [String])] = [
            ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
            ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
            ("ax-xxxl", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        let realMap = ["AIDRUN_UI_TEST_DISABLE_MAP": "0"]
        for variant in variants {
            let environment = Self.recordsSeed.merging(variant.environment) { _, new in new }.merging(realMap) { _, new in new }
            let app = launchVolunteerHome(extraEnvironment: environment, extraArguments: variant.arguments)
            openVolunteerRunRecordDetail(app)
            let send = app.buttons["runRecordMessageSend"]
            scrollTo(send, in: app, swipes: 16)
            attachScreenshot(app, name: "messages-volunteer-\(variant.name)-1-empty")
            send.tap()
            sleep(1)
            attachScreenshot(app, name: "messages-volunteer-\(variant.name)-2-blank")
            let phrase = app.buttons["快捷短语：下次可以再快一点"]
            for _ in 0..<4 where !phrase.isHittable { app.swipeDown() }
            if phrase.isHittable { phrase.tap() }
            scrollTo(send, in: app)
            send.tap()
            sleep(1)
            app.swipeUp()
            attachScreenshot(app, name: "messages-volunteer-\(variant.name)-3-sent")
            app.terminate()

            let runner = launchBlindHome(emptyOrders: false, extraEnvironment: environment, extraArguments: variant.arguments)
            _ = openRunnerRunRecordDetail(runner)
            let messages = runner.descendants(matching: .any)["runnerRunRecordMessages"].firstMatch
            scrollTo(messages, in: runner, swipes: 16)
            attachScreenshot(runner, name: "messages-runner-\(variant.name)-1")
            runner.terminate()
        }
    }

    /// 阶段收尾的三组截图（浅色 / 深色 / 最大字号 × 两个角色），附件在 result bundle 里。
    /// 不做像素断言：截图是给人看的证据，断言由上面两条用例负责。
    @MainActor
    func testRecordsTabScreenshotsInLightDarkAndLargestText() throws {
        let variants: [(name: String, environment: [String: String], arguments: [String])] = [
            ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
            ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
            ("ax-xxxl", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
             ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        for variant in variants {
            let environment = Self.recordsSeed.merging(variant.environment) { _, new in new }
            for role in ["runner", "volunteer"] {
                let app = role == "runner"
                    ? launchBlindHome(emptyOrders: false, extraEnvironment: environment, extraArguments: variant.arguments)
                    : launchVolunteerHome(extraEnvironment: environment, extraArguments: variant.arguments)
                openRecordsTab(app, title: role == "runner" ? "跑步记录" : "陪跑记录")
                attachScreenshot(app, name: "records-\(role)-\(variant.name)-top")
                app.swipeUp()
                attachScreenshot(app, name: "records-\(role)-\(variant.name)-bottom")
                app.terminate()
            }
        }
    }

    @MainActor
    func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 陪跑员端星火卡片：读屏第一层先念内容、后念把手。把手的排序优先级两端共用（`XinghuoMapView.cardPanel`），
    /// 盲人端那条用例只守盲人端 —— iOS 27 上撤掉 -1，这条在陪跑员端同样会红（#384）。
    @MainActor
    func testVolunteerXinghuoCardReadsContentBeforeHandle() throws {
        let app = launchVolunteerHome()
        let xinghuoTab = app.tabBars.firstMatch.waitForExistence(timeout: 20)
            ? app.tabBars.firstMatch.buttons["星火"]
            : app.buttons["星火"].firstMatch
        XCTAssertTrue(xinghuoTab.waitForExistence(timeout: 5), "「星火」标签不在")
        xinghuoTab.tap()

        let summary = app.descendants(matching: .any)["xinghuoSummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "星火页没起来")
        let cardScroll = app.descendants(matching: .any)["xinghuoCardScroll"].firstMatch
        XCTAssertTrue(cardScroll.exists, "卡片滚动容器不在")
        // 只比同一层（记忆 `swiftui-traversal-order-follows-paint-order`）。
        let topLevel = cardScroll.children(matching: .any).allElementsBoundByIndex
        let handleIndex = topLevel.firstIndex { $0.identifier == "xinghuoCardHandle" }
        let contentIndex = topLevel.firstIndex { $0.descendants(matching: .any)["xinghuoSummary"].exists }
        XCTAssertNotNil(handleIndex, "卡片第一层没有把手")
        XCTAssertLessThan(
            contentIndex ?? .max, handleIndex ?? -1,
            "陪跑员端把手排到了卡片内容前面。第一层：\(topLevel.map { "\($0.elementType.rawValue):\($0.identifier)" })"
        )
    }

    /// 星火页（调试版）：摘要句与今日足迹开关在，盲人端摘要不念别的盲人；整页过审计。
    @MainActor
    func testBlindXinghuoPageShowsSummaryAndPassesAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome()
        // iPad（iPadOS 18 起）的 `TabView` 是顶部浮动标签栏，XCUITest 里不是 `TabBar` —— 退回按名字找按钮。
        let xinghuoTab = app.tabBars.firstMatch.waitForExistence(timeout: 20)
            ? app.tabBars.firstMatch.buttons["星火"]
            : app.buttons["星火"].firstMatch
        XCTAssertTrue(xinghuoTab.waitForExistence(timeout: 5), "「星火」标签不在")
        xinghuoTab.tap()

        let summary = app.descendants(matching: .any)["xinghuoSummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "星火页没起来，后面的审计结果没有意义")
        // 盲人端摘要念同行的对数，不念在线志愿者数（2026-10-07 方向 A，#369）。
        XCTAssertTrue(summary.label.contains("跑友正在同行"), "摘要句该念同行的跑友对数，实际：\(summary.label)")
        XCTAssertFalse(summary.label.contains("陪跑员在线"), "盲人端摘要不该再念在线志愿者数，实际：\(summary.label)")
        XCTAssertFalse(summary.label.contains("视障跑者在等待"), "盲人端摘要不该念别的盲人")
        // 足迹一律显示，开关已去掉（负责人 2026-09-24）。
        XCTAssertFalse(app.switches["xinghuoFootprintToggle"].exists, "今日足迹开关又回来了 —— 负责人要的是默认显示、没有开关")

        // 卡片的滚动容器只能贴底、按内容定高。它一旦铺满全屏，就会吃掉所有拖动手势，
        // 地图拖不动（负责人 2026-09-23 真机反馈）—— 占位图构建里看不出地图拖没拖动，
        // 但看得出这个容器占了多大。
        let cardScroll = app.descendants(matching: .any)["xinghuoCardScroll"].firstMatch
        XCTAssertTrue(cardScroll.exists, "卡片滚动容器不在")

        // 卡片两档（负责人 2026-09-23）。档位跨启动记在 `@AppStorage` 里，上一次运行可能停在收起档 —— 先复原。
        let handle = app.buttons["xinghuoCardHandle"]
        XCTAssertTrue(handle.exists, "卡片把手不在，或者不是按钮 —— 读屏用户拖不了，只能靠它是个按钮来换档")
        if (handle.value as? String) == "已收起" {
            handle.tap()
        }
        XCTAssertEqual(handle.value as? String, "已展开")

        let screenHeight = app.windows.firstMatch.frame.height
        let expandedTop = settledMinY(of: cardScroll)
        // 高度量卡片本体（里面的 ScrollView）：容器的 frame 是子元素的并集，
        // 会把往卡片上方伸出去的把手命中区也算进去。
        let cardBody = cardScroll.scrollViews.firstMatch
        let expandedHeight = cardBody.frame.height
        XCTAssertGreaterThan(
            expandedTop, screenHeight * 0.4,
            "卡片滚动容器从 \(Int(expandedTop)) pt 开始，盖住了上半屏的地图"
        )
        // 只比**同一层**：`descendants` 逐层枚举，拿第 1 层的把手和更深的摘要句比下标，比的是深度
        // （记忆 `swiftui-traversal-order-follows-paint-order`）。
        let topLevel = cardScroll.children(matching: .any).allElementsBoundByIndex
        let handleIndex = topLevel.firstIndex { $0.identifier == "xinghuoCardHandle" }
        let contentIndex = topLevel.firstIndex { $0.descendants(matching: .any)["xinghuoSummary"].exists }
        XCTAssertLessThan(
            contentIndex ?? .max, handleIndex ?? -1,
            "把手排到了卡片内容前面，读屏第一下听到的不再是人数。第一层：\(topLevel.map { "\($0.elementType.rawValue):\($0.identifier)" })"
        )
        // 面板要让地图占主导（负责人 2026-09-24「再压缩短一点」）。上限按默认字号定，
        // 上一版实测展开 377 / 收起 292，两条都会红。
        XCTAssertLessThanOrEqual(
            expandedHeight, 280,
            "展开的卡片有 \(Int(expandedHeight)) pt 高，地图又被压小了"
        )
        try audit(app)

        // 收起：面板上沿下移，读屏要用的一个不少。
        let summaryLabel = summary.label
        handle.tap()
        XCTAssertEqual(handle.value as? String, "已收起", "点把手没换档")
        let collapsedTop = settledMinY(of: cardScroll)
        print("[xinghuo] card top expanded=\(expandedTop) collapsed=\(collapsedTop) collapsedHeight=\(cardBody.frame.height) screen=\(screenHeight)")
        XCTAssertGreaterThan(
            collapsedTop, expandedTop + 60,
            "收起后面板上沿只从 \(Int(expandedTop)) 移到 \(Int(collapsedTop))，地图没多出来"
        )
        XCTAssertTrue(summary.isHittable, "收起后摘要句不在了")
        XCTAssertEqual(summary.label, summaryLabel, "收起后读屏念的摘要句变了 —— 收起只该换视觉")
        // `.firstMatch` 不能省：`FlowActionButton` 在 XCUITest 的树里是 `Button > Button` 两层同名同框
        // （外层是 `accessibilityElement(children: .ignore)` 合成的），不带它 `isHittable` 撞上多重匹配恒为 false。
        XCTAssertTrue(app.buttons["听见星光"].firstMatch.isHittable, "收起后「听见星光」不在了")
        XCTAssertLessThanOrEqual(
            cardBody.frame.height, 120,
            "收起的卡片还有 \(Int(cardBody.frame.height)) pt 高 —— 收起该是一行"
        )
        try audit(app)

        // 复原，不给下一次运行留下收起档。
        handle.tap()
        XCTAssertEqual(handle.value as? String, "已展开")

        // 真拖（前面都是轻点）。2026-09-24 负责人报「拖的时候上下抽搐」：把手随卡片移动、位移按自身坐标算，
        // 位移在拖动中反复被减回 0，松手时的惯性预测甚至会反向 —— 拖了不换档。慢拖再停住，预测≈实际位移。
        dragHandle(handle, by: 150)
        XCTAssertEqual(handle.value as? String, "已收起", "往下拖 150pt 没收起")
        dragHandle(handle, by: -150)
        XCTAssertEqual(handle.value as? String, "已展开", "往上拖 150pt 没展开")
    }

    private func dragHandle(_ handle: XCUIElement, by dy: CGFloat) {
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.1,
            thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)),
            withVelocity: .slow,
            thenHoldForDuration: 0.3
        )
    }

    /// 等弹簧动画停下再量（连续两次读数相同才算停）。
    private func settledMinY(of element: XCUIElement, timeout: TimeInterval = 3) -> CGFloat {
        var last = element.frame.minY
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.25)
            let current = element.frame.minY
            if abs(current - last) < 0.5 { return current }
            last = current
        }
        return last
    }

    // MARK: - 首次使用引导

    /// 全新安装第一次进首页，必须自动给到引导；按「知道了」之后回到首页。
    ///
    /// 这条是**唯一**覆盖自动进入路径的用例 —— 其余所有 UI 用例都走默认的「已看过」分支
    /// （见 `launchBlindHome` 的 `forcingFirstRunHelp`），删了它就没有任何东西
    /// 证明引导真的会出现。
    @MainActor
    func testBlindFirstRunHelpAppearsOnFirstLaunchAndReturnsHome() throws {
        let app = launchBlindHome(forcingFirstRunHelp: true)

        let done = app.descendants(matching: .any)["blindRunnerHelpDoneButton"].firstMatch
        XCTAssertTrue(
            done.waitForExistence(timeout: 20),
            "全新安装第一次进首页没有出现引导。没人教的话，两指双击求助这个手势谁都猜不到"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHelpRepeatButton"].firstMatch.exists,
            "引导页缺少「再听一遍」。一次性播报漏听就再也拿不回来，这一页最需要重听"
        )

        done.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
                .waitForExistence(timeout: 20),
            "按「知道了」之后没回到首页"
        )
    }

    @MainActor
    func testBlindFirstRunHelpPassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome(forcingFirstRunHelp: true)
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHelpDoneButton"].firstMatch
                .waitForExistence(timeout: 20),
            "引导页没起来，后面的审计结果没有意义"
        )
        try audit(app)
    }

    /// Mock 横幅必须待在状态栏那一条里，不许压到导航栏上。
    ///
    /// 它此前挂在 `.safeAreaInset(edge: .top)` 上，而各路由自己建 `NavigationStack` ——
    /// 外层的安全区改动压不动里面那条栏。2026-09-05 iPhone 16 Pro 实测：横幅
    /// `y 0..101.3`、导航栏 `y 62..116`、标题 `y 73.7..94.3`，标题整条被盖住。
    /// 直接后果是 `.contrast` 审计采到横幅的黄底黑字、报的却是被盖住的标题，
    /// 创建预约 / 使用帮助 / 服务成就三条审计用例随机红 —— 失败元素的
    /// Element Screenshot 就是那条黄横幅本身。
    ///
    /// 用 frame 相交判而不是「横幅存不存在」：真正的不变式是**它不遮挡导航**，
    /// 把它藏起来只是达成这条的一种方式。
    @MainActor
    func testMockBannerStaysClearOfTheNavigationBar() throws {
        let app = launchBlindHome(forcingFirstRunHelp: true)
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHelpDoneButton"].firstMatch
                .waitForExistence(timeout: 20),
            "引导页没起来，下面要比的两个 frame 没有意义"
        )

        let banner = app.descendants(matching: .any)["mockEnvironmentBanner"].firstMatch
        // 明确 skip 而不是静默通过：横幅是 `#if DEBUG` + Mock 专属，别的构建里本来就没有，
        // 「没跑」和「跑过了」必须可区分。
        try XCTSkipUnless(
            banner.waitForExistence(timeout: 5),
            "这个构建里没有 Mock 横幅（非 DEBUG 或非 Mock 环境）—— 这条断言无从判定"
        )

        let navigationBar = app.navigationBars.firstMatch
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 10), "引导页没有导航栏，没有参照物")

        XCTAssertFalse(
            banner.frame.intersects(navigationBar.frame),
            """
            Mock 横幅 \(banner.frame) 压在导航栏 \(navigationBar.frame) 上，页面标题会被盖住。
            别把它改回 `.safeAreaInset(edge: .top)`：那条 inset 缩的是外层安全区，
            压不动各路由自己那条 `NavigationStack` 的导航栏，只会又盖回去。
            """
        )
    }

    /// 有订单时首页那张深蓝卡必须是**一个**无障碍元素，而且念出来是一句完整的话。
    ///
    /// 🔄 这条取代了改版前的 `testBlindHomeWithAnActiveOrderOffersAskQuestion`
    /// （「问一句」已从首页移入求助与安全中心，那个入口的用例在
    /// `testSafetyHubPutsEmergencyFirstInTheAccessibilityOrder` 一带）。
    ///
    /// 换过来的这条守的是设计里最要紧的那一点：**视障用户打开 App 第一句听到的就该是
    /// 最重要的信息，而且是一句完整的话** —— 不是被拆成时间、地点、姓名、小按钮各滑一次。
    /// 所以断言分两半：① 卡片本身是一个 button 元素；② 时间、地点、陪跑员三样都在它的
    /// label 里，而不是散成同层的兄弟元素。
    ///
    /// ⚠️ 不断言 label 的**逐字内容**：中文文案漂移在 UI 测试里误报率极高
    /// （记忆 `merged-prs-whose-tests-never-ran`）。断的是「这三样信息在不在同一个元素里」。
    @MainActor
    func testBlindHomeOrderCardIsOneElementThatReadsAsAFullSentence() throws {
        let app = launchBlindHome(emptyOrders: false)
        let card = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(
            card.waitForExistence(timeout: 20),
            "有订单的盲人首页没起来，后面的断言没有意义"
        )
        XCTAssertTrue(card.isHittable, "订单卡存在但够不着，等于没有")

        // 种子订单的出发地点（`MockAPIClient.seedDemoData`）。地点是这张卡上唯一
        // 「不在别处重复」的信息，拿它当「三样都进了同一个 label」的探针。
        XCTAssertTrue(
            card.label.contains("公园"),
            "订单卡的读屏标签里没有出发地点。当前 label：\(card.label)"
        )
        XCTAssertTrue(
            card.label.contains("下一次陪跑"),
            "订单卡的读屏标签没有以「下一次陪跑」开头 —— 那是它回答的第一个问题。当前 label：\(card.label)"
        )

        // 卡片内部的元素不许自己冒出来：底部那条「打开订单 ›」是给看得见的人的视觉线索，
        // 整张卡已经是按钮了，再冒一个同名元素就是同一个动作在读屏里出现两次。
        XCTAssertFalse(
            app.buttons["打开订单"].firstMatch.exists,
            "「打开订单」冒成了独立元素 —— 它应当对读屏隐藏，动作由卡片自己的 hint 说明"
        )
    }

    /// 有订单时首页两块内容都要够得着，且不被标签栏永久盖住。
    ///
    /// 🔄 取代改版前的 `testBlindHomeWithAnActiveOrderKeepsRepeatStatusReachable`：
    /// 「重复当前状态」已不在首页，而**「有订单态内容更长、更容易被底部固定条吃掉」这个
    /// 风险没有消失** —— 现在排在一起的是订单卡（含 52pt 大字，AX 档还会长）和预约块。
    ///
    /// 抓的是「滚到底也够不着」，不是「首屏内全露出来」—— 后者在这一态本就不合理，
    /// 真那么排会牺牲别的东西。
    @MainActor
    func testBlindHomeWithAnActiveOrderKeepsBothBlocksReachable() throws {
        let app = launchBlindHome(emptyOrders: false)
        let card = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20), "有订单的盲人首页没起来")

        let booking = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(
            booking.waitForExistence(timeout: 10),
            "有订单时预约入口不见了 —— 盲人同时最多能有 3 张未完成预约，这个入口不该消失"
        )

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "底部标签栏不在，遮挡判据没有参照物")

        var swipes = 0
        while booking.frame.maxY > tabBar.frame.minY && swipes < 4 {
            app.swipeUp()
            swipes += 1
        }

        XCTAssertLessThanOrEqual(
            booking.frame.maxY,
            tabBar.frame.minY,
            """
            滚了 \(swipes) 次，预约入口下沿仍是 \(booking.frame.maxY)，\
            压在标签栏上沿 \(tabBar.frame.minY) 之下 —— 它被永久盖住了，滚动也救不回来。
            """
        )
    }

    /// 匹配态（`PENDING_MATCH`）这一屏**没有**「继续等待」，而它该有的三样东西都在。
    ///
    /// 🔄 **2026-09-16 整条改向。** 原来它断言的是「后端 `ORDER_CANCELLATION_WARNING`
    /// 正文让用户点的那个控件真的在屏幕上」。项目负责人当日拍板删掉 `PENDING_MATCH` 那个
    /// 按钮（后端 `handleMatchTimeout` 每轮超时自己就把窗口往后推，客户端一次不调订单寿命
    /// 相同），于是原断言成了反向守卫：它会逼人把一个按了等于没按的按钮加回来。
    ///
    /// 那句后端文案的问题改由**客户端覆盖正文**解决，钉在
    /// `AppRealtimeCoordinatorTests.testCancellationWarningDropsTheDeletedButtonHintWhilePendingMatch`
    /// —— UI 测试是黑盒，读不到通知正文，只能在这里断言「控件确实不在」这一半。
    ///
    /// 剩下三样必须在，一样都不能少：
    /// 1. **「取消匹配」不滚动就够得着** —— 删掉「继续等待」之后它是这一态唯一的决定；
    /// 2. **二次确认里带「匹配规则说明」** —— 《互联网信息服务算法推荐管理规定》第十六条的
    ///    「显著方式告知」，改版把它原来的落点（那条滚动列表）整段换掉了（设计稿 §3.5）；
    /// 3. **「重复当前状态」在导航栏右侧** —— skill `aidrun-a11y-voice` 的硬规则，
    ///    系统 Speak Screen 读不到一次性 `announcement`，没有它盲人错过一次播报就拿不回来。
    @MainActor
    func testBlindOrderStatusMatchingStateOffersCancelAndRuleNoticeInsteadOfKeepWaiting() throws {
        let app = launchBlindHome(emptyOrders: false)
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(
            currentOrder.waitForExistence(timeout: 20),
            "有订单的盲人首页没起来，后面的断言没有意义"
        )
        currentOrder.tap()

        // 种子订单是 PENDING_MATCH（`MockAPIClient.seedDemoData`），落在骨架的「匹配」格。
        let statusCard = app.descendants(matching: .any)["blindOrderFlowStatusCard"].firstMatch
        XCTAssertTrue(statusCard.waitForExistence(timeout: 15), "订单页四步骨架没起来")

        XCTAssertFalse(
            app.descendants(matching: .any)["blindOrderStatusKeepWaitingButton"].firstMatch.exists,
            "PENDING_MATCH 又出现了「继续等待」—— 按了等于没按，而盲人无从发现这件事"
        )

        // ① 「取消匹配」。判据用 `frame` 边界不用 `isHittable`：后者只判中心点，
        // 一个上半截被底栏盖住的按钮照样是 true（与
        // `testBlindOrderStatusKeepsEmergencyReachableWithoutScrolling` 同源）。全程不滚动。
        let lastRow = app.descendants(matching: .any)["blindOrderFlowLastRowButton"].firstMatch
        XCTAssertTrue(lastRow.waitForExistence(timeout: 5), "信息列表最后一行不见了")
        XCTAssertEqual(lastRow.label, "取消匹配", "匹配态这一行的文案是设计稿原文")
        XCTAssertLessThanOrEqual(
            lastRow.frame.maxY,
            app.frame.maxY,
            """
            「取消匹配」下沿 \(lastRow.frame.maxY) 超出屏幕底 \(app.frame.maxY)，要下滑才够得到。\
            删掉「继续等待」之后它是这一态唯一的决定，放在首屏外等于这一态什么都做不了。
            """
        )

        // ③ 「重复当前状态」—— 先断言它在，再去点取消（弹窗会盖住导航栏）。
        XCTAssertTrue(
            app.descendants(matching: .any)["blindOrderFlowRepeatStatusButton"].firstMatch.exists,
            "导航栏右侧没有「重复当前状态」—— 盲人错过一次状态播报就再也拿不回来"
        )

        // ② 二次确认 + 里面那条「匹配规则说明」。
        lastRow.tap()
        let confirmCancel = app.buttons["确认取消"].firstMatch
        XCTAssertTrue(
            confirmCancel.waitForExistence(timeout: 5),
            "「取消匹配」没有二次确认 —— 这是不可逆动作"
        )
        let ruleNotice = app.buttons["匹配规则说明"].firstMatch
        XCTAssertTrue(
            ruleNotice.exists,
            """
            取消确认弹窗里没有「匹配规则说明」。改版把它原来的落点整段换掉了，\
            而算法告知是法规要求的「显著方式」—— 沉到设置页深处不算显著。
            """
        )
        // 不点「确认取消」：那会把种子订单毁掉，后面重跑这条用例就没有订单可用了。
        //
        // 🔴 **`.cancel` 那个按钮在这台机器上根本不在元素树里。**
        // 2026-09-16 真机实测（iPhone 16 Pro / iOS 26.6.1）：`confirmationDialog` 被渲染成
        // `Popover`，里面只有消息 `StaticText` + 我们声明的两个非 cancel 按钮，
        // 而 `Button("不取消", role: .cancel)` 被系统换成了
        // `identifier: 'PopoverDismissRegion', label: 'dismiss popup'`。
        // 按 `app.buttons["不取消"]` 找它必然落空 —— 这不是文案漂移，是呈现形态变了。
        //
        // ⚠️ **顺带一条产品事实，已记进交接**：那个唯一的退出口 label 是**英文**
        // 「dismiss popup」。读屏用户在一个中文的破坏性二次确认上，
        // 听到的退出方式是一句英文 —— 这是系统给的，不是我们的文案。
        //
        // 两条路都留着：旧系统把它渲染成操作表时 `不取消` 是真按钮。
        // `PopoverDismissRegion` 是**系统**的 identifier，App 侧不会产出它，
        // 所以这里对 `stale-ui-test-identifier` 显式豁免。
        let dismissRegion = app.descendants(matching: .any)["PopoverDismissRegion"].firstMatch  // guard:allow stale-ui-test-identifier
        if dismissRegion.exists {
            dismissRegion.tap()
        } else {
            app.buttons["不取消"].firstMatch.tap()
        }
    }

    /// 🔴 **非 `IN_PROGRESS` 的求助中心，底部必须是本地拨号，不是云端求助。**
    ///
    /// 这是 2026-09-16 引入四步骨架时新开的一个洞：骨架底部那枚「求助与安全」让求助中心
    /// 第一次可以在 `PENDING_MATCH` / `SCHEDULED_CONFIRMED` / `DRIVER_EN_ROUTE` /
    /// `DRIVER_ARRIVED` 打开，而云端求助两端都只在 `IN_PROGRESS` 开放（`AGENTS.md` §6）。
    /// 照走云端的真实后果：`beginCountdown` 在资格 guard 落 `.failed`、全屏倒计时不弹，
    /// 而骨架这一屏没有 `EmergencyStatusNotice` 的渲染点 ——
    /// **长按 3 秒之后屏幕零变化、一个字也不播。**
    ///
    /// 判据是**哪一个控件在底部**，不是点下去发生了什么：后者会真的走到拨号
    /// （DEBUG 下有 `EmergencyDialer` 的拦截，但不值得在这里赌）。
    @MainActor
    func testSafetyHubOutsideTheActiveRunOffersLocalDialInsteadOfCloudSOS() throws {
        let app = launchBlindHome(emptyOrders: false)
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()

        let entry = app.descendants(matching: .any)["blindOrderFlowSafetyHubButton"].firstMatch
        // 订单页 v7（#917）：求助在右上角胶囊，identifier 沿用。
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "匹配中右上角没有「求助」")
        entry.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["blindSafetyHub"].firstMatch.waitForExistence(timeout: 10),
            "求助中心没打开"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["blindSafetyHubLocalCall"].firstMatch.exists,
            "PENDING_MATCH 的求助中心底部不是「紧急呼叫」—— 云端那条在这一态发不出去"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["blindSafetyHubTriggerEmergency"].firstMatch.exists,
            """
            PENDING_MATCH 的求助中心还挂着云端「一键求助」。\
            按下去会静默失败：不弹倒计时、屏幕零变化、一个字不播。
            """
        )

        // 设计稿 §3.5 的迁移落点：「分享实时位置给家人 → 求助与安全中心」。
        // 只断存在、不断 `isHittable` —— 方格在 ScrollView 里，最后一格可能在首屏之外，
        // 而 SwiftUI 的 `ScrollView` 屏幕外子视图照样在无障碍树里
        //（`List` 才是压根不渲染，两种坑不一样）。
        XCTAssertTrue(
            app.descendants(matching: .any)["blindSafetyHubShareLiveLocation"].firstMatch.exists,
            "「分享实时位置给家人」没落到求助中心 —— 骨架换掉了它原来那条列表，功能就丢了"
        )

        app.descendants(matching: .any)["blindSafetyHubDismissButton"].firstMatch.tap()
    }

    // MARK: - 求助入口的位置

    /// 服务进行中，盲人端的求助按钮必须**不滚动**就在屏幕上。
    ///
    /// 2026-08-19 之前它排在滚动内容第 7 位（`actionSection`），上面压着状态卡、140pt 的
    /// 「打电话给志愿者」、行程分享、180pt 装饰地图 —— 内容顶到它约 700pt，而底部常驻条吃掉
    /// 约 164pt 后视口只剩约 550pt。**看不见屏幕的人在跑步中要先滑一段才摸得到求助。**
    /// 更阴的是它不稳定：拿不到志愿者位置时地图退化成一行文字，求助又回到首屏 ——
    /// 于是「手测了一次没问题」不代表下一次也在。
    ///
    /// 判据用 `frame` 边界而不是 `isHittable`：后者只判中心点，一个上半截被盖住的按钮照样是 true
    /// （与 `testBlindHomeWithoutAnOrderHidesAskQuestionAndKeepsRepeatStatusReachable` 同源）。
    /// 全程**一次滚动都不做** —— 这条断言的全部意义就是「不滚也在」。
    ///
    /// 2026-09-15：`IN_PROGRESS` 改走执行屏（`BlindActiveRunView`）之后，这一页的求助从
    /// 「一键求助」按钮变成了贴底的**求助中心**红块，标签随之改成 `hubAccessibilityLabel`。
    /// 断言的**不变式一个字没变**：不滚就在、≥64pt、上下沿都在屏内。
    @MainActor
    func testBlindOrderStatusKeepsEmergencyReachableWithoutScrolling() throws {
        let app = launchBlindHome(emptyOrders: false, seedOrderStatus: "IN_PROGRESS")
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(
            currentOrder.waitForExistence(timeout: 20),
            "有订单的盲人首页没起来，后面的断言没有意义"
        )
        currentOrder.tap()

        let emergency = app.buttons[Self.safetyHubLabel].firstMatch
        XCTAssertTrue(
            emergency.waitForExistence(timeout: 15),
            "服务进行中的订单状态页没有求助入口 —— 这一页最要紧的动作不在了"
        )
        XCTAssertGreaterThanOrEqual(
            emergency.frame.minY,
            app.frame.minY,
            "求助按钮上沿越过了屏幕顶，说明它其实在滚动区更上方、当前是被滚出去的"
        )
        XCTAssertLessThanOrEqual(
            emergency.frame.maxY,
            app.frame.maxY,
            """
            求助按钮下沿 \(emergency.frame.maxY) 超出屏幕底 \(app.frame.maxY)，要下滑才够得到。\
            它必须留在底部常驻条（`BlindOrderStatusView.repeatStatusArea`）里；\
            往那条常驻区加东西之前，先想清楚多的那一行值不值得把求助顶下去。
            """
        )
        XCTAssertGreaterThanOrEqual(
            emergency.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "盲人端主动作触达高度不得低于 64pt"
        )

        // 「重复当前状态」这个**功能**必须跨页可达且位置一致（WCAG 3.2.6）。
        //
        // 2026-09-16 它在这一屏换了载体：跑步中的主按钮就是「播报当前数据」，
        // 按下去调的是同一个 `viewModel.repeatStatus()`（播状态 + 里程 / 时长 / 配速）。
        // 导航栏那枚小图标在这一幕收起 —— 两枚按钮播同一段话，对看不见屏幕的人
        // 只是多一次误触面。所以断言换成主按钮，**不变式没变**：不滚就在、≥64pt。
        let announce = app.descendants(matching: .any)["blindOrderFlowPrimaryButton"].firstMatch
        XCTAssertTrue(
            announce.waitForExistence(timeout: 5),
            "跑步中没有主按钮 —— 它是盲人按一下就听全当前状态与三个数字的唯一入口"
        )
        XCTAssertEqual(
            announce.label, "播报当前数据",
            "跑步中的主按钮换了文案 —— 位置可以不动，但这一格承担的是「重复当前状态」"
        )
        XCTAssertGreaterThanOrEqual(
            announce.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "盲人端主动作触达高度不得低于 64pt"
        )
        XCTAssertLessThanOrEqual(
            announce.frame.maxY, app.frame.maxY,
            "主按钮下沿超出屏幕底，要下滑才够得到"
        )

        // 「问一句」2026-09-15 搬进求助中心（屏 2）第三格。**它没有被删、也没有被降级成
        // 纯 accessibility action** —— 后者会把不开读屏的低视力用户永久排除在外
        // （记忆 `low-vision-visual-channel-unaudited`）。所以这里断言的是
        // 「打开求助中心之后，那一格作为一个真实可见元素存在」，不是「某个动作名存在」。
        emergency.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindSafetyHubAskQuestion"].firstMatch
                .waitForExistence(timeout: 10),
            "「问一句」在求助中心里不存在 —— 从执行屏搬走之后它没有落到任何地方"
        )
        // 求助中心必须能退回去，否则跑者被关在这一层里。
        let dismiss = app.descendants(matching: .any)["blindSafetyHubDismissButton"].firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5), "求助中心没有「收起，返回跑步」")
        dismiss.tap()
    }

    /// 汇合态的主按钮是「开始跑步」，按下去真的开跑（后端 #346：盲人按下 = 同意 + 开始）。
    ///
    /// 单测（`BlindStartRunTests`）钉的是「按钮是什么」与 view model 发不发请求；
    /// 这一条钉的是**中间那根线**：按钮 → `handleFlowPrimaryAction` → `startRun` →
    /// 订单推进到 `IN_PROGRESS` → 倒计时 → 主按钮原位换成「播报当前数据」。
    /// 任何一环没接上，屏幕上的表现都是「点了没反应」—— 对盲人端那就是事故。
    ///
    /// 点之前先确认按钮在屏内、可点：底部常驻的「求助与安全」就在它正下方，
    /// 点偏了会弹出求助层（记忆 `ui-test-tap-lands-on-persistent-sos-bar`）。
    @MainActor
    func testBlindRunnerCanStartTheRunFromTheArrivalScreen() throws {
        let app = launchBlindHome(emptyOrders: false, seedOrderStatus: "DRIVER_ARRIVED")
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()

        let primary = app.descendants(matching: .any)["blindOrderFlowPrimaryButton"].firstMatch
        XCTAssertTrue(primary.waitForExistence(timeout: 15), "汇合态没有主按钮")
        XCTAssertEqual(primary.label, "开始跑步", "汇合态的主按钮不是「开始跑步」")
        XCTAssertGreaterThanOrEqual(
            primary.frame.height, Self.minimumBlindPrimaryButtonHeight,
            "盲人端主动作触达高度不得低于 64pt"
        )
        XCTAssertLessThanOrEqual(primary.frame.maxY, app.frame.maxY, "主按钮要下滑才够得到")
        XCTAssertTrue(primary.isHittable, "主按钮被盖住了，点下去会落到别的东西上")

        primary.tap()

        // 先是原位的「准备中」（请求在途 + 三秒倒计时）。只等最终文案的话，倒计时被整个跳过也照样通过。
        let preparing = NSPredicate(format: "label == %@", "准备中")
        wait(for: [expectation(for: preparing, evaluatedWith: primary)], timeout: 5)

        // 倒计时三秒后，主按钮原位换成跑步中的「播报当前数据」。
        let running = NSPredicate(format: "label == %@", "播报当前数据")
        let became = expectation(for: running, evaluatedWith: primary)
        wait(for: [became], timeout: 15)
        XCTAssertFalse(
            app.staticTexts["紧急呼叫"].exists,
            "点开始跑步却弹出了紧急呼叫 —— 点击落在了求助条上"
        )
    }

    // MARK: - 汇合态取消（后端 #682，iOS #395）

    /// XCUI 回报的 frame 带浮点误差。只用于「撑满最小高度」这类断言。
    private static let frameRoundingTolerance: CGFloat = 0.01

    /// 打开汇合态订单页。`cancelAfterSeconds` = 可取消时刻距现在多少秒（负数 = 已到点），
    /// `nil` = 后端没给（出口关着）。
    @MainActor
    private func openArrivedOrderPage(cancelAfterSeconds: Int?) -> XCUIApplication {
        var environment: [String: String] = [:]
        if let cancelAfterSeconds {
            environment["AIDRUN_UI_TEST_BLIND_CANCEL_AFTER_SECONDS"] = String(cancelAfterSeconds)
        }
        let app = launchBlindHome(emptyOrders: false, seedOrderStatus: "DRIVER_ARRIVED", extraEnvironment: environment)
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindOrderFlowLastRowButton"].firstMatch.waitForExistence(timeout: 15),
            "汇合态订单页没起来"
        )
        return app
    }

    /// 信息卡在汇合态排得长，那一行可能在首屏下面。只在内容区滑，不碰底栏（求助与安全在那里）。
    @MainActor
    private func scrollArrivalCancelRowIntoView(_ row: XCUIElement, app: XCUIApplication) {
        var swipes = 0
        while swipes < 5, !(row.exists && row.isHittable && row.frame.maxY <= app.frame.maxY * 0.75) {
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
            swipes += 1
        }
    }

    /// 没到点：行在、置灰、读屏标签说出几点可以取消并建议先打电话（负责人 2026-10-17 拍板）。
    @MainActor
    func testArrivalCancelIsDisabledAndSaysWhenBeforeTheServerTime() throws {
        let app = openArrivedOrderPage(cancelAfterSeconds: 10 * 60)
        let row = app.descendants(matching: .any)["blindOrderFlowArrivalCancelRow"].firstMatch
        scrollArrivalCancelRowIntoView(row, app: app)
        XCTAssertTrue(row.exists, "汇合态后端给了时刻，却没有「取消本单」")
        XCTAssertFalse(row.isEnabled, "没到点就能按 —— 按下去只会听到 409")
        XCTAssertTrue(row.label.hasPrefix("取消本单，"), "实际：\(row.label)")
        XCTAssertTrue(row.label.hasSuffix("之后可以取消，先给陪跑员打电话"), "读屏没说出几点可以取消：\(row.label)")
        // 行是 `.frame(minHeight: 64)` 撑出来的，XCUI 量回来是 63.99999999999994（浮点误差，2026-10-17 真机）。
        // 容差 0.01pt 只吃这一点误差；真缺陷（例如退化成 52pt 的纯展示行）照样红。
        XCTAssertGreaterThanOrEqual(
            row.frame.height, Self.minimumBlindPrimaryButtonHeight - Self.frameRoundingTolerance, "触达高度低于 64pt"
        )

        row.tap()
        XCTAssertFalse(app.buttons["确认取消"].waitForExistence(timeout: 2), "置灰的行点下去弹出了取消确认")
    }

    /// 到点：可按，走既有二次确认，确认后订单取消、这一行随之消失。
    @MainActor
    func testArrivalCancelIsTappableAfterTheServerTimeAndConfirmsFirst() throws {
        let app = openArrivedOrderPage(cancelAfterSeconds: -60)
        let row = app.descendants(matching: .any)["blindOrderFlowArrivalCancelRow"].firstMatch
        scrollArrivalCancelRowIntoView(row, app: app)
        XCTAssertTrue(row.exists)
        XCTAssertTrue(row.isEnabled, "到点之后仍是灰的")
        XCTAssertTrue(row.isHittable)

        row.tap()
        let confirm = app.buttons["确认取消"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "取消是不可逆动作，必须先确认一次")
        XCTAssertFalse(app.staticTexts["紧急呼叫"].exists, "点到了紧急入口")
        confirm.tap()

        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: row)], timeout: 15)
    }

    /// 后端没给时刻（出口关着）：不出现。「遇到问题」那一行照旧在。
    @MainActor
    func testArrivalCancelIsAbsentWhenTheServerGivesNoTime() throws {
        let app = openArrivedOrderPage(cancelAfterSeconds: nil)
        let lastRow = app.descendants(matching: .any)["blindOrderFlowLastRowButton"].firstMatch
        scrollArrivalCancelRowIntoView(lastRow, app: app)
        XCTAssertTrue(lastRow.exists)
        XCTAssertEqual(lastRow.label, "遇到问题")
        XCTAssertFalse(
            app.descendants(matching: .any)["blindOrderFlowArrivalCancelRow"].firstMatch.exists,
            "后端关了这条出口，页面却给了取消入口 —— 按下去必然 403"
        )
    }

    /// 页面开着跨过可取消时刻：不用任何操作，最多一轮轮询（5 秒）后变可按。
    @MainActor
    func testArrivalCancelBecomesTappableWhileThePageStaysOpen() throws {
        // 45 秒：种子时刻在 App 启动时算，启动 + 进订单页在真机上要 10–20 秒，留足「起点是灰的」那一段。
        let app = openArrivedOrderPage(cancelAfterSeconds: 45)
        let row = app.descendants(matching: .any)["blindOrderFlowArrivalCancelRow"].firstMatch
        scrollArrivalCancelRowIntoView(row, app: app)
        XCTAssertTrue(row.exists)
        XCTAssertFalse(row.isEnabled, "这条用例要从置灰开始，起点不对就什么都没验")

        let enabled = NSPredicate(format: "isEnabled == true")
        wait(for: [expectation(for: enabled, evaluatedWith: row)], timeout: 70)
        XCTAssertFalse(row.label.contains("之后可以取消"), "变可按了，读屏还在说要等：\(row.label)")
    }

    /// 求助中心（屏 2）打开后，**读屏第一个念到的必须是「一键求助」**。
    ///
    /// 它在视觉上贴在最底下，遍历顺序却排第一 —— 这两件事靠两样东西，各管一个系统版本
    /// （`BlindSafetyHubView.body`）：iOS 26 及以前靠**声明顺序**（`accessibilitySortPriority`
    /// 那时排不动叠放层，`docs/research/swiftui-voiceover-traversal-order-20260814.md`）；
    /// iOS 27 声明顺序失效、靠 `accessibilitySortPriority(1)`（#384）。
    /// 这条断言是那个结构唯一的守卫：在 iOS 27 上撤掉优先级它就红（2026-10-14 真机基线）。
    @MainActor
    func testSafetyHubPutsEmergencyFirstInTheAccessibilityOrder() throws {
        let app = launchBlindHome(emptyOrders: false, seedOrderStatus: "IN_PROGRESS")
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()

        let entry = app.buttons[Self.safetyHubLabel].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "执行屏没有求助入口")
        entry.tap()

        let hub = app.descendants(matching: .any)["blindSafetyHub"].firstMatch
        XCTAssertTrue(hub.waitForExistence(timeout: 10), "求助中心没打开")

        // 只比**同一次枚举里**的元素：`allElementsBoundByAccessibilityElement` 是逐层枚举，
        // 跨深度比下标恒不成立（记忆 `swiftui-traversal-order-follows-paint-order`）。
        // 所以这里问的是「弹层根下第一个可访问后代是不是它」。
        let first = hub.descendants(matching: .any).allElementsBoundByAccessibilityElement.first
        XCTAssertEqual(
            first?.identifier,
            "blindSafetyHubTriggerEmergency",
            """
            求助中心第一个可访问元素是 \(first?.identifier ?? "（空）")，不是一键求助。\
            读屏用户要多划过几站才摸得到这一层里唯一救命的那个动作。
            """
        )

        app.descendants(matching: .any)["blindSafetyHubDismissButton"].firstMatch.tap()
    }

    /// #376：跑到一半凭证过期。整条链按顺序钉住：
    /// ① 订单详情第二次起 401（mock 开关）→ 横幅出现，**没有**被踢回登录页；
    /// ② 打开求助中心（叠放弹层）→ 仍不登出，底部是本地拨号「紧急呼叫」，没有云端「一键求助」；
    /// ③ 底栏里的「现在重新登录」→ 二次确认 → 这时才回到登录页（跑步页没有返回键，这是跑步中唯一的出口）。
    ///
    /// ② 守两件事：「判离开订单页看导航路径、不看 `onDisappear`」—— 挂回 `onDisappear` 的话，
    /// 弹层一出来就可能被登出；以及提示**不许盖住「求助与安全」**（第一版浮层横幅真机上就盖住了它）。
    @MainActor
    func testRunnerKeepsTheSessionWhenTheTokenExpiresMidRunAndLogsOutAfterLeaving() throws {
        let app = launchBlindHome(
            emptyOrders: false,
            seedOrderStatus: "IN_PROGRESS",
            extraEnvironment: ["AIDRUN_UI_TEST_UNAUTHORIZED_AFTER_FIRST_ORDER_DETAIL": "1"]
        )
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()

        // ① 第二次轮询（约 5 秒后）拿到 401。
        let banner = app.descendants(matching: .any)["sessionExpiryDeferralBanner"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "跑步中 401 之后没有出现登录过期横幅")
        let relogin = app.buttons["sessionExpiryReloginButton"].firstMatch
        XCTAssertTrue(relogin.exists, "提示里缺「现在重新登录」")
        XCTAssertGreaterThanOrEqual(
            relogin.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "「现在重新登录」只有 \(relogin.frame.height)pt，低于盲人端 64pt 触达下限"
        )
        XCTAssertFalse(app.buttons["获取验证码"].exists, "跑步中 401 不许退回登录页")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "App 不会代你发送求助")).firstMatch.exists,
            "横幅必须说清 App 不会代你发送求助"
        )

        // ② 求助中心：本地拨号，不是云端。
        let entry = app.buttons[Self.safetyHubLabel].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "执行屏没有求助入口")
        XCTAssertFalse(
            banner.frame.intersects(entry.frame),
            "登录过期提示 \(banner.frame) 盖住了「求助与安全」\(entry.frame)"
        )
        XCTAssertTrue(entry.isHittable, "「求助与安全」按不到")
        entry.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindSafetyHub"].firstMatch.waitForExistence(timeout: 10),
            "求助中心没打开"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["blindSafetyHubLocalCall"].firstMatch.exists,
            "登录过期时求助中心底部应是本地拨号「紧急呼叫」"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["blindSafetyHubTriggerEmergency"].firstMatch.exists,
            "登录过期时不许再给云端「一键求助」"
        )
        XCTAssertFalse(app.buttons["获取验证码"].exists, "弹出求助中心不许把人登出")
        app.descendants(matching: .any)["blindSafetyHubDismissButton"].firstMatch.tap()

        // ③ 「现在重新登录」→ 确认 → 登出。
        XCTAssertTrue(relogin.waitForExistence(timeout: 5))
        relogin.tap()
        let confirm = app.alerts.buttons["重新登录"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "「现在重新登录」没有二次确认")
        XCTAssertFalse(app.buttons["获取验证码"].exists, "确认之前不许登出")
        confirm.tap()
        XCTAssertTrue(
            app.buttons["获取验证码"].firstMatch.waitForExistence(timeout: 15),
            "确认重新登录之后应回到登录页"
        )
    }

    /// 志愿者端服务中页，求助入口必须待在**屏幕上三分之一**，不和常规操作按钮混在一起。
    ///
    /// 2026-08-19 之前它是底部面板上方那个全宽 64pt 红色 `PrimaryButton`：与「结束服务」
    /// 「取消订单」同一个组件、同一个宽度、同样落在拇指自然区，而且面板高度按内容自适应，
    /// 于是它的垂直位置**会上下漂移**。对标产品无一例外把安全入口做成地图角落的悬浮图标
    /// （见 `docs/research/volunteer-sos-button-placement-20260819.md`）。
    ///
    /// 误触在这一侧撤不回来：后端对志愿者的 `FALSE_ALARM` 恒 403
    /// `EMERGENCY_VOLUNTEER_CANNOT_DISMISS`。所以「远离拇指区」是安全要求，不是观感偏好。
    ///
    /// `blindRunUITests` 里的 `assertEmergencyActionIsUsable` 管的是「点得到」，与本条互补：
    /// 那条防它被挤出可视区，这条防它被挪回操作按钮堆里。
    @MainActor
    func testVolunteerInServiceSOSStaysOutOfTheActionButtonCluster() throws {
        // 有在途订单时**打开 App 就直接进服务页**（设计交付 v3 §4.1 三岔路的第二岔），
        // 不再经过首页那张当前订单卡 —— 那张卡仍然在，只是这条路径上碰不到它了。
        let app = launchVolunteerHome(seedOrderStatus: "IN_PROGRESS")
        // 跑步中页（#218）藏了系统导航栏，认头卡的 identifier 而不是导航栏标题。
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch.waitForExistence(timeout: 25),
            "冷启动没有直接进跑步中页"
        )

        let sos = app.buttons["volunteerServiceSOSButton"].firstMatch
        XCTAssertTrue(sos.waitForExistence(timeout: 10), "服务进行中必须提供求助入口")
        // 存在 ≠ 点得到：它曾被三数字卡整个盖住，而本条只量位置和尺寸，照样是绿的（#217）。
        XCTAssertTrue(sos.isHittable, "求助按钮存在但点不到 —— 被别的层盖住了")
        XCTAssertLessThan(
            sos.frame.midY,
            app.frame.minY + app.frame.height * 0.4,
            """
            求助按钮中心落在 \(sos.frame.midY)，已经进了屏幕下 60%（拇指自然区）。\
            它此前正是这样和「结束服务」「取消订单」挤在一起、且位置随面板高度漂移的。
            """
        )
        // 志愿者端走 Apple 的 44pt 线（`guard.mjs` 的 `small-touch-target` 显式排除
        // `/blindRun/Volunteer/`），这里量的是别把求助按钮做成一个图标大小的点。
        XCTAssertGreaterThanOrEqual(sos.frame.height, 44, "求助按钮触达高度不足 44pt")
        XCTAssertGreaterThanOrEqual(sos.frame.width, 44, "求助按钮触达宽度不足 44pt")

        // 2026-09-26 起它打开的是跑步中求助面板（DECISIONS-v2 V5），读屏念面板入口那一句，
        // 「一键求助」留给面板里那枚真正发求助的按钮（见下一条用例）。
        XCTAssertEqual(sos.label, Self.volunteerRunHelpEntryLabel)
    }

    /// 跑步中求助面板：三个出口都在、紧急按钮够大、**轻点弹的是 §6 锁定文案的确认框**，
    /// 而不是直接发出。长按 3 秒那条路径（直接发）不在这里按 —— 按下去会真的走云端链路。
    @MainActor
    func testVolunteerRunHelpPanelOffersPauseSupportAndConfirmedEmergency() throws {
        let app = launchVolunteerHome(seedOrderStatus: "IN_PROGRESS")
        // 跑步中页（#218）藏了系统导航栏，认头卡的 identifier。
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch.waitForExistence(timeout: 25),
            "冷启动没有直接进跑步中页"
        )

        app.buttons["volunteerServiceSOSButton"].firstMatch.tap()
        let panel = app.descendants(matching: .any)["volunteerRunHelpPanel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "跑步中「求助」没有打开求助面板")
        XCTAssertTrue(app.descendants(matching: .any)["volunteerRunHelpPause"].firstMatch.exists, "缺「需要停下来」")
        XCTAssertTrue(app.descendants(matching: .any)["volunteerRunHelpSupport"].firstMatch.exists, "缺「联系客服」")
        // 后端 #445 起跑步中可按（#565，DECISIONS-v2 V5 已改）。
        let ring = app.descendants(matching: .any)["volunteerRunHelpRing"].firstMatch
        XCTAssertTrue(ring.exists, "缺「让对方的手机响起来」")
        XCTAssertTrue(ring.label.contains("的手机响起来"), ring.label)

        let emergency = app.descendants(matching: .any)["volunteerRunHelpEmergency"].firstMatch
        XCTAssertTrue(emergency.waitForExistence(timeout: 5))
        XCTAssertTrue(emergency.isHittable, "紧急求助按钮存在但点不到")
        XCTAssertGreaterThanOrEqual(emergency.frame.height, 63.5, "紧急求助按钮触达高度不足 64")

        if #available(iOS 17.0, *) { try audit(app) }

        emergency.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "轻点紧急求助必须先弹确认框")
        XCTAssertTrue(
            alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", Self.lockedConfirmationPrefix)).firstMatch.exists,
            "确认框不是 AGENTS.md §6 的锁定文案"
        )
        alert.buttons["取消"].tap()
        XCTAssertTrue(panel.exists, "取消之后面板还在，什么都没发出")
    }

    /// #381：陪跑员跑到一半凭证过期 → 求助面板底部是本地拨号「紧急呼叫」，不是云端「紧急求助」；
    /// 轻点弹的是只列 120 / 110 的拨号框，**不是** §6 的云端确认框。
    /// 拨号在 UI 测试构建里被 `EmergencyDialer` 拦着，这里也只点「取消」。
    @MainActor
    func testVolunteerRunHelpPanelOffersLocalCallAfterTheTokenExpiresMidRun() throws {
        let app = launchVolunteerHome(
            seedOrderStatus: "IN_PROGRESS",
            extraEnvironment: ["AIDRUN_UI_TEST_UNAUTHORIZED_AFTER_FIRST_ORDER_DETAIL": "1"]
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch.waitForExistence(timeout: 25),
            "冷启动没有直接进跑步中页"
        )
        // 第二次轮询（约 5 秒后）拿到 401。
        let banner = app.descendants(matching: .any)["sessionExpiryDeferralBanner"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "陪跑员跑步中 401 之后没有进入暂缓")
        XCTAssertFalse(app.buttons["获取验证码"].exists, "跑步中 401 不许退回登录页")

        app.buttons["volunteerServiceSOSButton"].firstMatch.tap()
        let panel = app.descendants(matching: .any)["volunteerRunHelpPanel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "跑步中「求助」没有打开求助面板")

        // #437：另外三行都要带登录凭证调云端，登录过期时按下去必然 401 —— 不可按，且说清为什么。
        for identifier in ["volunteerRunHelpPause", "volunteerRunHelpRing", "volunteerRunHelpSupport"] {
            let row = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(row.exists, "面板里缺 \(identifier)")
            XCTAssertFalse(row.isEnabled, "\(identifier) 登录过期后还能按")
            XCTAssertTrue(row.label.contains("登录已过期，暂时用不了"), "\(identifier) 没说为什么按不了：\(row.label)")
        }

        let localCall = app.descendants(matching: .any)["volunteerRunHelpLocalCall"].firstMatch
        XCTAssertTrue(localCall.waitForExistence(timeout: 5), "登录过期后面板里没有本地拨号「紧急呼叫」")
        scrollTo(localCall, in: app)
        XCTAssertFalse(
            app.descendants(matching: .any)["volunteerRunHelpEmergency"].firstMatch.exists,
            "登录过期后面板里还留着云端「紧急求助」—— 按下去只会在确认、等待之后告诉你没发出"
        )
        XCTAssertTrue(localCall.label.hasPrefix("紧急呼叫"), localCall.label)
        XCTAssertTrue(localCall.isHittable, "「紧急呼叫」存在但点不到")
        XCTAssertGreaterThanOrEqual(localCall.frame.height, 63.5, "「紧急呼叫」触达高度不足 64")

        localCall.tap()
        let medical = app.buttons["拨打120"].firstMatch
        XCTAssertTrue(medical.waitForExistence(timeout: 5), "轻点「紧急呼叫」没有弹出本地拨号框")
        XCTAssertTrue(app.buttons["拨打110"].firstMatch.exists, "拨号框缺 110")
        XCTAssertFalse(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", Self.lockedConfirmationPrefix)).firstMatch.exists,
            "弹的是云端求助确认框，不是本地拨号框"
        )
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "App 不会代你发送求助")).firstMatch.exists,
            "拨号框必须说清 App 不会代你发送求助"
        )
        // iOS 26 起这个拨号框在 iPhone 上是锚在按钮上的浮层，**没有「取消」**，
        // 点浮层外任意处关闭（iOS 27.0.1 真机现场：只有一块铺满全屏的系统关闭区）。
        // 点屏幕下方 90% 处：面板内容（止于约 540pt）下面的空白，离每个按钮都远。
        // 别点顶部 —— 那里是状态栏，触点不进 App，浮层关不掉（真机试过）。
        let cancel = app.buttons["取消"].firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        }
        let dialogGone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: medical)
        wait(for: [dialogGone], timeout: 5)
        XCTAssertTrue(panel.exists, "关掉拨号框之后面板还在")

        // 「不调云端」的行为证据：云端那条路在暂缓期会落到「求助未发出」并显示在跑步页上。
        // 只断言拨号框弹出来了的话，按钮同时把 `onEmergency` 也调了，这条照样绿。
        app.descendants(matching: .any)["volunteerRunHelpDismiss"].firstMatch.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch.waitForExistence(timeout: 5),
            "收起面板后没回到跑步页"
        )
        XCTAssertFalse(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "未发出")).firstMatch.exists,
            "按的是本地拨号，却走了一遍云端求助（页面上出现了「求助未发出」）"
        )
    }

    /// 长按 2 秒结束陪跑 —— 这一条只量**形状**：读屏取得到、触达够大、标签带着「要按多久」。
    ///
    /// 行为那一半在 `blindRunUITests.testMockVolunteerOrderFlowSmoke` 里走指针路径
    /// （`press(forDuration:)`），两条路最终调的是同一个 `VolunteerFinishLongPressButton.fire()`。
    /// **不在这里 `tap()` 再断言订单结束了**：`XCUIElement.tap()` 注入的是物理触摸，
    /// 不经过 accessibility action，而公开 API 里没有「执行默认无障碍动作」的口子 ——
    /// 那样写必红，且红得毫无信息量（元素找得到、`isEnabled` 为真、点完纹丝不动）。
    ///
    /// 文案逐字是什么由 `VolunteerFinishLongPressTests` 钉住，这里不抄 ——
    /// UI 用例里抄中文文案的误报率见记忆 `merged-prs-whose-tests-never-ran`。
    @MainActor
    func testVolunteerFinishEscortControlIsReachableAndBigEnough() throws {
        // 有在途订单时**打开 App 就直接进服务页**（设计交付 v3 §4.1 三岔路的第二岔），
        // 不再经过首页那张当前订单卡 —— 那张卡仍然在，只是这条路径上碰不到它了。
        let app = launchVolunteerHome(seedOrderStatus: "IN_PROGRESS")
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch.waitForExistence(timeout: 25),
            "冷启动没有直接进跑步中页"
        )

        let finish = app.descendants(matching: .any)["volunteerFinishEscortButton"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 10), "服务进行中必须给陪跑员结束入口")
        // 63.5 而不是 64：真机量出来是 63.999999999999886 —— `minHeight: 64` 经过一轮
        // 布局取整后的浮点噪声，不是真的矮了。留半点余量仍然分得出 44pt 与 64pt 两档。
        XCTAssertGreaterThanOrEqual(
            finish.frame.height,
            63.5,
            "结束陪跑的触达高度只有 \(finish.frame.height)pt，不足 64"
        )
        XCTAssertFalse(
            finish.label.isEmpty,
            "结束陪跑在无障碍树里没有标签 —— 容器上的 identifier 盖掉子元素时就是这个样子"
        )
        XCTAssertTrue(
            finish.label.contains("2"),
            "标签里没有「按多久」这个数字：\(finish.label)。读屏用户没别的地方能知道要按 2 秒"
        )
    }

    /// 跑步中页（v2 画布 ⑤，#218）：竖屏 / 横屏 / AX3 各截一张对照画布，并各跑一次无障碍审计。
    ///
    /// 横屏是这一屏的老问题：旧页面高 402pt 时底部面板只剩 60pt。审计的 `.textClipped` 与
    /// `.hitRegion` 管裁切和遮挡；截图给人看「和其他 v2 页像不像」。
    @MainActor
    func testVolunteerRunningPageScreenshotsAndAuditInPortraitLandscapeAndAX3() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let variants: [(name: String, arguments: [String], landscape: Bool)] = [
            ("portrait", [], false),
            ("landscape", [], true),
            ("ax3", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"], false),
        ]
        for variant in variants {
            XCUIDevice.shared.orientation = .portrait
            let app = launchVolunteerHome(seedOrderStatus: "IN_PROGRESS", extraArguments: variant.arguments)
            let card = app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 25), "\(variant.name)：冷启动没有直接进跑步中页")
            if variant.landscape { rotateToLandscape(app) }
            // 等 track 那一拍把数字填上；横屏再多等一拍，否则截到的是旋转动画途中的帧（画面侧着、半边黑）。
            sleep(variant.landscape ? 4 : 2)
            // 横屏用整屏截图：`app.screenshot()` 在这台机器的横屏下只截到一条侧着的窄条（2026-09-26）。
            let shot = XCTAttachment(screenshot: variant.landscape ? XCUIScreen.main.screenshot() : app.screenshot())
            shot.name = "volunteer-running-\(variant.name)"
            shot.lifetime = .keepAlways
            add(shot)
            try audit(app)
            app.terminate()
        }
    }

    // MARK: - 横屏与宽窗口

    /// 横屏审计。**这是本仓库唯一能验「横屏裁切」的通道** ——
    /// `docs/review/blind-app-full-review-20260812.md` §6 第 11 项（M 档，WCAG 1.3.4）
    /// 说的就是这块：单测覆盖不到布局，而此前 12 条 UI 用例**全部**在 `setUp` 里钉死竖屏，
    /// 于是「横屏一个字都没被验过」和「审计全绿」长期同时成立。
    ///
    /// 审计里真正抓这件事的是 `.textClipped` 与 `.hitRegion`：矮窗口下被装饰地图挤扁的文本、
    /// 被底部常驻条盖住的按钮，都从这两条出来。
    @MainActor
    func testBlindRunnerHomeInLandscapePassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
                .waitForExistence(timeout: 20),
            "盲人首页没起来，后面的审计结果没有意义"
        )
        rotateToLandscape(app)
        try audit(app)
    }

    @MainActor
    func testBlindBookingInLandscapePassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome()
        let start = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        XCTAssertTrue(waitForBookingScreen(app), "下单页没起来")
        rotateToLandscape(app)
        try audit(app)
    }

    /// 订单状态页横屏。这一页横屏最吃亏：状态卡 + 同行地图（此前写死 180pt）+ 生命周期
    /// 全排在一列里，而横屏可用高度只有约 390pt。
    @MainActor
    func testBlindOrderStatusInLandscapePassesAccessibilityAudit() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit 需要 iOS 17+ 运行时")
        }
        let app = launchBlindHome(emptyOrders: false)
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()
        // 探针换成骨架的状态卡（2026-09-16）。原来等的是
        // `blindOrderStatusKeepWaitingButton` —— 那个按钮在 `PENDING_MATCH` 已经删掉，
        // 继续等它的话这一页**永远等不到**，而失败信息会写着「订单状态页没起来」，
        // 指向一个根本不存在的故障。状态卡在四步骨架的四态里都有，是更稳的探针。
        XCTAssertTrue(
            app.descendants(matching: .any)["blindOrderFlowStatusCard"].firstMatch
                .waitForExistence(timeout: 15),
            "订单状态页没起来"
        )
        rotateToLandscape(app)
        try audit(app)
    }

    /// 宽窗口下正文列必须收窄，不许铺满整屏。
    ///
    /// 静态审计抓不到这一条：一行横跨 1024pt 的文字**没有任何**审计问题 ——
    /// 有 label、不裁切、对比度达标。它只是让低视力用户把字放大后要横扫整屏，
    /// 换行时找不回下一行的行首（`BlindLayout.readableContentWidth` 里有完整理由）。
    ///
    /// **在 iPhone 横屏上就是真检查，不是只有 iPad 才算数**：iPhone 16 Pro 横屏 852pt，
    /// 已经宽过 700pt 的列宽。前置断言保证窗口真的够宽，否则这条会静默变成空过。
    @MainActor
    func testBlindPagesKeepPrimaryActionsWithinReadableWidthOnWideWindows() throws {
        let app = launchBlindHome()
        let start = app.descendants(matching: .any)["blindRunnerHomeStartBookingButton"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20), "盲人首页没起来")
        rotateToLandscape(app)

        let windowWidth = app.windows.firstMatch.frame.width
        try XCTSkipUnless(
            windowWidth > Self.readableContentWidth,
            "窗口只有 \(windowWidth)pt，不宽于 \(Self.readableContentWidth)pt —— 这条断言在这台设备上无从判定"
        )

        XCTAssertLessThanOrEqual(
            start.frame.width,
            Self.readableContentWidth,
            "「预约新的陪跑」宽 \(start.frame.width)pt，超过可读列宽 —— 内容列没有收窄"
        )
        // 反向锚一下：收窄不等于收没了。触达下限仍是 64pt（`AGENTS.md` §8，
        // 且 `scripts/hooks/guard.mjs` 的 small-touch-target 在静态面上守同一条）。
        XCTAssertGreaterThanOrEqual(
            start.frame.height,
            Self.minimumBlindPrimaryButtonHeight,
            "横屏收窄之后主按钮被压到 64pt 以下"
        )
        XCTAssertTrue(start.isHittable, "横屏下「预约新的陪跑」够不着")
    }

    // MARK: - Helpers

    /// 转横屏并等布局落定。
    ///
    /// 转完必须等一次：`XCUIDevice.orientation` 的 setter 一返回，SwiftUI 还没重排完，
    /// 立刻断言 `frame` 拿到的是旧值。用 `waitForExistence` 而不是 `sleep` ——
    /// 等的是一次真实的查询往返，快的设备上不会白等满一秒。
    @MainActor
    private func rotateToLandscape(_ app: XCUIApplication) {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock {
            await MainActor.run { XCUIDevice.shared.orientation = .portrait }
        }
        _ = app.windows.firstMatch.waitForExistence(timeout: 5)
    }

    /// `BlindLayout.readableContentWidth` 的副本。XCUITest 是黑盒，进不了 app 的类型 ——
    /// 只能抄一份。抄错的方向是安全的：把生产值调**大**而这里没跟，断言会红不会绿。
    private static let readableContentWidth: CGFloat = 700
    static let minimumBlindPrimaryButtonHeight: CGFloat = 64

    /// 与 `VolunteerRunCopy.navButtonLabel` 逐字一致（理由同上：UI 测试拿不到 App 的类型）。
    private static let volunteerRunHelpEntryLabel = "求助与安全"
    /// `EmergencySafetyCopy.confirmationMessage` 的开头。只比开头：志愿者侧末尾追加了撤销说明。
    private static let lockedConfirmationPrefix = "是否确认进入求助状态？确认后，本次服务将标记为异常"

    /// 盲人端陪跑中那块贴底的求助中心。这条是打开求助菜单的入口
    /// —— 按下去什么都还没发出去，所以刻意不叫「一键求助」。
    // ⚠️ 与 `EmergencySafetyCopy.hubAccessibilityLabel` 逐字一致。中文文案漂移
    // `guard.mjs` **抓不到**（实测误报 93%，那条守卫只判 identifier 形状的键），
    // 而本仓库 CI 跑不了 XCTest —— 漂了不会有任何信号，只会在真机上红成
    // 「执行屏没有求助入口」这种指向完全错误的失败信息。
    private static let safetyHubLabel = "求助与安全，打开求助选项"

    // 🗑 `minimumBlindPrimaryButtonScreenShare = 0.25` 已删除（零引用）。
    //
    // 它服务的是 `testBlindRunnerPrimaryButtonDominatesTheScreen`，而那条用例在
    // 2026-09-16 换成了 `testBlindRunnerHomeGivesTheLargestBlockToTheUpcomingOrder`
    // —— 比两块之间的相对大小，不再比固定占屏比。
    //
    // 顺带解决一条长红：固定占屏比在 iPad Air 5（窗口高 820）上永远是 23.7% < 25%，
    // 记忆 `verified-on-one-device-is-not-verified` 记着它连续三次复测一字未变。
    // 那条红的根因不是按钮太小，是**阈值写成了与屏高绑定的固定比例**。

    /// 低版本设备上明确 skip 而不是静默通过 —— 「没跑」和「跑过了」必须可区分。
    // MARK: 先通个电话 · 见面安排单（#434）

    /// 打开一张 `PENDING_INTRO_CALL` 的单，陪跑员已交一版安排单（Mock 种子：开跑推迟 30 分钟、集合点挪到东门）。
    /// 订单页一进来就自动弹通话页，安排单在第一次拉通话数据时就有 ⇒ 直接落在 B3。
    @MainActor
    private func openBlindIntroCallPlanReview() -> XCUIApplication {
        let app = launchBlindHome(
            emptyOrders: false,
            seedOrderStatus: "PENDING_INTRO_CALL",
            extraEnvironment: ["AIDRUN_UI_TEST_SEED_INTRO_CALL_PLAN": "1"]
        )
        let currentOrder = app.descendants(matching: .any)["blindRunnerHomeOrderCard"].firstMatch
        XCTAssertTrue(currentOrder.waitForExistence(timeout: 20), "有订单的盲人首页没起来")
        currentOrder.tap()
        return app
    }

    /// B3「确认见面安排」（视觉稿 v2 ③ B3）：
    /// - 标题是一个读屏元素，念「陪跑员李已提交见面安排，共 2 项变更。」（去星号）；
    /// - 下面五项各自一个元素，**从上到下**是 开跑时间 → 集合地点 → 具体见面位置 → 上衣颜色 → 固定句；
    /// - 「有异议，打电话沟通」「确认见面安排」在底部**同高**且 ≥ 64pt（订单页 v7 #917：胶囊 52pt 可见、64pt 可点）；
    ///   「更换陪跑员」在顶栏「···」里；
    /// - 右上角「求助」不滚动就在屏内、点得到；
    /// - 整页过一遍无障碍审计。
    ///
    /// ⚠️ 「焦点落在标题上」XCUITest 读不到（没有读 VoiceOver 焦点的接口）：这里钉的是焦点要落的那个元素
    /// 存在、是标题、文案对；焦点本身要开 VoiceOver 真机听。
    @available(iOS 17.0, *)
    @MainActor
    func testBlindIntroCallPlanReviewReadsInOrderKeepsTheDecisionButtonsBigAndPassesAudit() throws {
        let app = openBlindIntroCallPlanReview()

        let title = app.descendants(matching: .any)["blindIntroCallPlanTitle"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20), "没有落到 B3 —— 安排单种子没生效，或子状态没以服务端安排单为准")
        XCTAssertEqual(title.label, "陪跑员李已提交见面安排，共 2 项变更。")

        let rowIds = [
            "blindIntroCallPlanRowTime", "blindIntroCallPlanRowPlace", "blindIntroCallPlanRowMeetSpot",
            "blindIntroCallPlanRowColors", "blindIntroCallPlanRowGreeting"
        ]
        var lastMinY = title.frame.minY
        for id in rowIds {
            let row = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "B3 缺了 \(id) 这一项")
            XCTAssertGreaterThan(row.frame.minY, lastMinY, "\(id) 不在上一项下面 —— 朗读顺序被打乱了")
            lastMinY = row.frame.minY
        }
        let timeRow = app.descendants(matching: .any)["blindIntroCallPlanRowTime"].firstMatch
        XCTAssertTrue(timeRow.label.hasPrefix("开跑时间，已变更："), "改过的时间没念「已变更」：\(timeRow.label)")
        let placeRow = app.descendants(matching: .any)["blindIntroCallPlanRowPlace"].firstMatch
        XCTAssertTrue(placeRow.label.contains("距原地点约"), "改过的集合点没念离原地点多远：\(placeRow.label)")

        // 审计在**落地位置**跑，先于下面的滚动。滚到底之后再审，头部那几行会落到导航栏后面与它下沿的
        // 渐隐区里，取到的是模糊底色 —— 2026-10-16 真机首轮「剩余 19 分钟」「开跑时间」「已变更」三条
        // Contrast 就是这样来的（元素截图只有蓝灰底）。与 `occludingBarTop` 处理底栏是同一类遮挡。
        try audit(app)

        // 右上角「求助」：不滚动就在屏内、点得到（订单页 v7 #917）。
        let safetyHub = app.descendants(matching: .any)["blindOrderFlowSafetyHubButton"].firstMatch
        XCTAssertTrue(safetyHub.waitForExistence(timeout: 5))
        XCTAssertTrue(safetyHub.isHittable, "右上角「求助」被盖住了")
        XCTAssertLessThan(safetyHub.frame.midY, app.frame.midY, "「求助」应在屏幕上方")
        XCTAssertGreaterThanOrEqual(safetyHub.frame.height, Self.minimumBlindPrimaryButtonHeight)

        // 两枚决定按钮在底栏，不用滚动。
        let confirm = app.descendants(matching: .any)["blindIntroCallConfirmPlanButton"].firstMatch
        let dispute = app.descendants(matching: .any)["blindIntroCallDisputePlanButton"].firstMatch
        for button in [confirm, dispute] {
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertTrue(button.isHittable, "\(button.identifier) 点不到")
        }
        XCTAssertEqual(confirm.label, "确认见面安排")
        XCTAssertEqual(dispute.label, "有异议，打电话沟通")
        XCTAssertGreaterThanOrEqual(confirm.frame.height, Self.minimumBlindPrimaryButtonHeight)
        XCTAssertEqual(
            confirm.frame.height, dispute.frame.height, accuracy: 0.5,
            "「确认」与「有异议」不一样高 —— 视觉稿要求同高，免得让人觉得被迫同意"
        )
        XCTAssertLessThan(dispute.frame.minY, confirm.frame.minY, "稿 v7 ③：「有异议」在上、「确认」在下")

        // 「更换陪跑员」收进顶栏「···」（负责人 11-09 第 9 条）。
        let more = app.descendants(matching: .any)["blindOrderTopBarMoreMenu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "顶栏没有「···」")
        more.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["blindIntroCallDeclineButton"].firstMatch.waitForExistence(timeout: 5),
            "「···」里没有「更换陪跑员」"
        )
    }

    /// 按「确认见面安排」→ 订单约好，通话页收起，订单页信息卡多出「具体见面位置」「陪跑员上衣」两行。
    /// 这一条钉的是中间那根线：按钮 → `confirmIntroCallPlan`（带版本）→ Mock 成单写入安排单 → 订单页渲染。
    @MainActor
    func testConfirmingTheMeetupPlanLandsOnTheAgreedOrderWithTheMeetSpot() throws {
        let app = openBlindIntroCallPlanReview()
        let title = app.descendants(matching: .any)["blindIntroCallPlanTitle"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20), "没有落到 B3")

        let confirm = app.descendants(matching: .any)["blindIntroCallConfirmPlanButton"].firstMatch
        scrollTo(confirm, in: app)
        XCTAssertTrue(confirm.isHittable, "「确认见面安排」点不到，下面那一下会点到底栏的求助")
        confirm.tap()

        XCTAssertTrue(
            title.waitForNonExistence(timeout: 15),
            "确认之后通话页没有收起 —— 订单没转到「约好」"
        )
        // 订单页 v7（#917）：具体见面位置接在地点行后面，上衣颜色写进陪跑员那一行。
        let place = app.descendants(matching: .any)["blindOrderStagePlace"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10), "约好页没有地点行")
        XCTAssertTrue(place.label.contains("东门保安亭左侧"), "地点行没带具体见面位置：\(place.label)")
        let volunteer = app.descendants(matching: .any)["blindOrderStageVolunteerRow"].firstMatch
        XCTAssertTrue(volunteer.waitForExistence(timeout: 5), "约好页没有陪跑员那一行")
        XCTAssertTrue(volunteer.label.contains("红色上衣"), "陪跑员那一行没带上衣颜色：\(volunteer.label)")
    }

    /// 约跑页（#806）起来了没有。
    @MainActor
    func waitForBookingScreen(_ app: XCUIApplication, timeout: TimeInterval = 20) -> Bool {
        app.descendants(matching: .any)["matchFirstBookingPage"].firstMatch.waitForExistence(timeout: timeout)
    }

    /// - Parameter emptyOrders: `true` 走无订单首页（默认，绝大多数用例要的就是这一态）。
    ///   传 `false` 就不设 `AIDRUN_UI_TEST_EMPTY_MOCK_ORDERS`，`MockAPIClient` 会 seed 一张
    ///   `PENDING_MATCH` 订单（`MockAPIClient.swift:1924-1933`）—— 不需要另造 mock。
    /// - Parameter seedOrderStatus: 把那张种子订单直接钉在某个 `RunOrderStatus` 的 raw value 上
    ///   （例 `"IN_PROGRESS"`）。要验服务进行中的页面时用它，别去点订单页底部那三个 mock 按钮 ——
    ///   那要先滚到最底、连点三次，慢且是误触的温床。只在 `emptyOrders: false` 时有意义。
    @MainActor
    func launchBlindHome(
        emptyOrders: Bool = true,
        forcingFirstRunHelp: Bool = false,
        seedOrderStatus: String? = nil,
        extraEnvironment: [String: String] = [:],
        extraArguments: [String] = [],
        tapsAfterLaunch: Bool = true
    ) -> XCUIApplication {
        let app = XCUIApplication()
        addTeardownBlock {
            await MainActor.run { app.terminate() }
        }
        app.launchEnvironment["AIDRUN_UI_TEST_RESET_STATE"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_RESET_TOKEN"] = UUID().uuidString
        app.launchEnvironment["AIDRUN_UI_TEST_FORCE_DEMO_LOCATION"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_API_ENV"] = "mock"
        app.launchEnvironment["AIDRUN_UI_TEST_ACTIVE_ROLE"] = "blind_runner"
        app.launchEnvironment["AIDRUN_UI_TEST_ACCESS_TOKEN"] = "mock_jwt_token_for_testing"
        // 注意是 PRESEEDED 不是 PRESEED —— 与 blindRunUITests.launchApp 保持一致，
        // 写错不会报错，只会静默进到「资料未填」分支，然后审计的是错的那一页。
        app.launchEnvironment["AIDRUN_UI_TEST_PRESEEDED_BLIND_PROFILE"] = "1"
        if emptyOrders {
            app.launchEnvironment["AIDRUN_UI_TEST_EMPTY_MOCK_ORDERS"] = "1"
        }
        if let seedOrderStatus {
            app.launchEnvironment["AIDRUN_UI_TEST_SEED_ORDER_STATUS"] = seedOrderStatus
        }
        app.launchEnvironment["AIDRUN_UI_TEST_PREFILL_PROFILE_FORM"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_DISABLE_WEBSOCKET"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_DISABLE_MAP"] = "1"
        // 不传就跳过首次引导。`blindRunApp.applyUITestLaunchConfigurationIfNeeded` 默认把
        // 「已看过」置位 —— 否则每条用例一进首页就被引导页挡住，二十多条断言全红。
        if forcingFirstRunHelp {
            app.launchEnvironment["AIDRUN_UI_TEST_FORCE_FIRST_RUN_HELP"] = "1"
        }

        // 记录页截图 / 审计用（深色、最大字号、历史种子），只加不覆盖上面的基线。
        app.launchEnvironment.merge(extraEnvironment) { _, new in new }
        app.launchArguments += extraArguments

        addUIInterruptionMonitor(withDescription: "系统权限弹窗") { alert in
            for title in ["允许", "好", "使用App时允许", "OK", "Allow"] {
                let button = alert.buttons[title]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }

        app.launch()
        // 「点任意处即停」的全屏遮罩（响铃 `RunnerRingOverlay`）会被下面这一下按停 ——
        // 表现是「遮罩没出来」，其实它出现过约 1 秒（`ui-test-red-triage-20260927.md` #10 #11）。
        guard tapsAfterLaunch else { return app }
        // 触发一次 interruption monitor，否则弹窗要等下一次交互才被处理。
        //
        // **不能用 `app.tap()`** —— 它敲的是屏幕正中，而首页正中现在是「开始约跑」，
        // 一启动就被导航进下单页，然后每条用例都报「找不到 blindRunnerHomeStartBookingButton」，
        // 看起来像首页没起来。改敲顶部地图区：那一层 `allowsHitTesting(false)`，
        // 是这一页唯一保证不会触发任何动作的地方（设置齿轮在右上，dx 0.5 躲得开）。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        return app
    }

    /// 志愿者首页。与 `launchBlindHome` 分开而不是加一个 role 参数：两边要设的
    /// preseed 变量集合不同（志愿者要 profile + available，盲人要 profile + prefill），
    /// 合成一个函数会变成一串互斥的 if，改一次错一次。
    ///
    /// ⚠️ **`PRESEEDED` 不是 `PRESEED`** —— 写错不会报错，只会静默进到「资料未填」分支，
    /// 然后审计的是错的那一页（与 `launchBlindHome` 上那条注释同一个坑）。
    /// - Parameter seedOrderStatus: 同 `launchBlindHome` 的同名参数。传非空值时一并置上
    ///   `PRESEEDED_VOLUNTEER_ACTIVE_ORDER`，让志愿者首页确实认这张单为「当前订单」。

    /// 🔴 **志愿者首屏的影响力区必须渲染出东西来。**
    ///
    /// 钉的是一个真机上发生过、而单测完全照不到的缺陷：那一块原来写成
    /// `Group { if let summary = ..., summary.isRenderable { content } }`，
    /// 条件不成立时整个 Group 解析成空，而 **`.task` 挂在空子树上不会触发** ——
    /// 于是 `summary` 永远是 nil ⇒ 永远渲染空 ⇒ 永远不加载。
    /// 单测直接调 `loadIfNeeded()`，绕过了视图，所以一路全绿而线上什么都没有。
    ///
    /// 2026-09-14 首屏改版后这条缺陷的复发面**更大**了（新首屏全是条件卡片），
    /// 所以用例跟着搬到新结构上，而不是随旧结构一起删掉。
    @MainActor
    func testVolunteerHomeShowsTheIncentiveCard() {
        let app = launchVolunteerHome()

        // 前提断言：首屏本身确实渲染了。少了这条，下面那条失败时分不清是
        // 「影响力区没渲染」还是「整屏都没渲染」。
        let identityRow = app.descendants(matching: .any)["volunteerProfileIdentityRow"]
        XCTAssertTrue(identityRow.waitForExistence(timeout: 25), "首屏整体没出来 —— 这不是影响力区的问题")
        XCTAssertTrue(
            app.staticTexts["置顶"].waitForExistence(timeout: 20),
            "分区标题都没有 —— 这不是影响力区的问题"
        )

        let card = app.descendants(matching: .any)["volunteerHomeIncentiveCard"]
        let loading = app.descendants(matching: .any)["volunteerHomeIncentiveLoading"]
        let failure = app.descendants(matching: .any)["volunteerHomeIncentiveFailure"]

        // 三态**必有其一**。一个都没有 = 视图压根没渲染，就是那个 `.task` 缺陷复发了。
        let anyState = card.waitForExistence(timeout: 20) || loading.exists || failure.exists
        XCTAssertTrue(anyState, "「置顶」里成就那三种状态一个都没出现 —— .task 没触发，影响力区把自己锁死了")

        // Mock 环境下数据是齐的，应该落在正式内容那一态。
        XCTAssertTrue(card.exists, "Mock 数据齐全时应该渲染正式内容，实际落到了占位态")
        XCTAssertTrue(
            app.descendants(matching: .any)["volunteerHomeIncentiveAchievementsLink"].exists,
            "「查看服务成就」必须在合成元素之外，否则 VoiceOver 点不到"
        )
    }

    /// 🔴 **滑动开启「可服务」必须给辅助技术留一个标准 action。**
    ///
    /// VoiceOver / Switch Control / Voice Control 会彻底改变用户的物理交互方式，
    /// 很多人根本不触碰屏幕（Apple Developer Forums 线程 729098）——
    /// 只有裸拖拽手势的话，这一屏唯一的主操作对他们等于不存在。
    ///
    /// 实现走 `.accessibilityRepresentation { Button(…) }`：无障碍树里是一枚普通按钮，
    /// 而指针路径仍然只有滑动。**验红方式**：删掉那个 modifier，元素退回 `.other`，
    /// `app.buttons[...]` 立刻找不到，这条必挂。
    ///
    /// 🔴 **这条**只**断言无障碍树的形状，不断言点它会怎样** —— 因为 XCUITest 做不到：
    /// `XCUIElement.tap()` 注入的是一次**物理触摸**，落在真实那棵视图上（只有 `DragGesture`），
    /// 根本不经过 accessibility action；公开 API 里也没有「执行默认无障碍动作」这个口子。
    /// 照着写会得到一条**必红且红得毫无信息量**的用例（实测：按钮找得到、`isEnabled` 为真，
    /// 而 tap 之后开关纹丝不动）。
    ///
    /// 「按下去真的会开」由下面那条拖拽用例覆盖 —— 两条路径调的是**同一个** `activate()`，
    /// 所以「按钮在」+「`activate()` 是对的」合起来就是这条要求的完整覆盖。
    @MainActor
    func testAvailabilitySliderExposesAStandardActionToAssistiveTech() {
        // 默认 `preseedVolunteerAvailable` 为真，那会渲染成「进入接单」那一枚 —— 要的是关闭态。
        let app = launchVolunteerHome(available: false)

        let slider = app.buttons["向右滑动，我现在有空陪跑"]
        XCTAssertTrue(
            slider.waitForExistence(timeout: 25),
            "滑动 CTA 在无障碍树里不是按钮 —— 不触碰屏幕的用户没有任何办法开启可服务开关"
        )
        XCTAssertTrue(slider.isEnabled, "资质已通过的志愿者，这枚按钮必须是可用的")
        // 关闭态下**不许**出现开启态那枚按钮：那会让读屏用户听到一枚此刻没有意义的按钮。
        XCTAssertFalse(app.buttons["进入接单"].exists, "关闭态不该同时暴露开启态的按钮")
    }

    /// 首屏徽章区那个「全部 N 枚 ›」入口。滚到它为止再返回。
    ///
    /// ⚠️ 标题里带**枚数**（`全部 3 枚`），所以只能按 `accessibilityLabel` 找，不能按可见文字找。
    /// 那个 label 的单一来源是 `VolunteerHomeIncentiveCopy.achievementsLinkTitle`。
    @MainActor
    private func achievementsEntry(_ app: XCUIApplication) -> XCUIElement {
        let entry = app.descendants(matching: .any)["查看服务成就"].firstMatch
        if entry.waitForExistence(timeout: 20) { return entry }
        var drags = 0
        while !entry.exists && drags < 8 {
            app.swipeUp()
            drags += 1
        }
        return entry
    }

    @MainActor
    func launchVolunteerHome(
        seedOrderStatus: String? = nil,
        available: Bool = true,
        extraEnvironment: [String: String] = [:],
        extraArguments: [String] = [],
        seedInvites: Int? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        addTeardownBlock {
            await MainActor.run { app.terminate() }
        }
        app.launchEnvironment["AIDRUN_UI_TEST_RESET_STATE"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_RESET_TOKEN"] = UUID().uuidString
        app.launchEnvironment["AIDRUN_UI_TEST_FORCE_DEMO_LOCATION"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_API_ENV"] = "mock"
        app.launchEnvironment["AIDRUN_UI_TEST_ACTIVE_ROLE"] = "volunteer"
        app.launchEnvironment["AIDRUN_UI_TEST_ACCESS_TOKEN"] = "mock_jwt_token_for_testing"
        app.launchEnvironment["AIDRUN_UI_TEST_PRESEEDED_VOLUNTEER_PROFILE"] = "1"
        if available {
            app.launchEnvironment["AIDRUN_UI_TEST_PRESEEDED_VOLUNTEER_AVAILABLE"] = "1"
        }
        // 未完成培训滑不开开关。这里的用例测的是已经能接单的陪跑员。
        app.launchEnvironment["AIDRUN_MOCK_VOLUNTEER_TRAINING_COMPLETED"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_DISABLE_WEBSOCKET"] = "1"
        app.launchEnvironment["AIDRUN_UI_TEST_DISABLE_MAP"] = "1"
        if let seedOrderStatus {
            app.launchEnvironment["AIDRUN_UI_TEST_PRESEEDED_VOLUNTEER_ACTIVE_ORDER"] = "1"
            app.launchEnvironment["AIDRUN_UI_TEST_SEED_ORDER_STATUS"] = seedOrderStatus
        }
        if let seedInvites {
            app.launchEnvironment["AIDRUN_UI_TEST_SEED_INVITES"] = String(seedInvites)
        }

        // 记录页截图 / 审计用（深色、最大字号、历史种子），只加不覆盖上面的基线。
        app.launchEnvironment.merge(extraEnvironment) { _, new in new }
        app.launchArguments += extraArguments

        addUIInterruptionMonitor(withDescription: "系统权限弹窗") { alert in
            for title in ["允许", "好", "使用App时允许", "OK", "Allow"] {
                let button = alert.buttons[title]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }

        app.launch()
        // 触发一次 interruption monitor。敲顶部地图区 —— 志愿者首页那一层同样不接受点击，
        // 是这一页唯一保证不触发任何动作的地方。
        // 有邀请卡时不敲：那个位置落在压暗层上，一敲就把卡收起了。
        if seedInvites == nil {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        }
        return app
    }
}
