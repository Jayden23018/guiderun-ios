import XCTest

// 盲人首页没有订单时：预约卡占满剩余高度，下方按用户状态放内容。
// OpenSpec `redesign-blind-home-idle-state`。
@MainActor
extension AccessibilityAuditTests {
    private func launchReturningRunner(period: String = "this", favorite: Bool = false) -> XCUIApplication {
        var environment = ["AIDRUN_UI_TEST_SEED_HOME_HISTORY": period]
        if favorite { environment["AIDRUN_UI_TEST_SEED_HOME_FAVORITE"] = "1" }
        return launchBlindHome(emptyOrders: false, extraEnvironment: environment)
    }

    private func keepScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func testBlindHomeNewRunnerCardFillsTheScreen() {
        let app = launchBlindHome()
        let card = element(app, "blindRunnerHomeStartBookingButton")
        XCTAssertTrue(card.waitForExistence(timeout: 20))

        XCTAssertGreaterThan(card.frame.height / app.windows.firstMatch.frame.height, 0.65)
        XCTAssertFalse(element(app, "blindHomeRunSummary").exists)
        XCTAssertFalse(element(app, "blindHomeStartPlaceRow").exists)
        keepScreenshot(app, "idle-new-runner")
    }

    func testBlindHomeReturningRunnerSeesRunsAndStartRow() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("performAccessibilityAudit 需要 iOS 17") }
        let app = launchReturningRunner()
        let summary = element(app, "blindHomeRunSummary")
        XCTAssertTrue(summary.waitForExistence(timeout: 20))
        XCTAssertTrue(summary.label.contains("跑了 3 次"), summary.label)
        XCTAssertEqual(element(app, "blindHomeStartPlaceRow").label, "用当前定位出发")
        keepScreenshot(app, "idle-returning")
        try audit(app)

        summary.tap()

        XCTAssertTrue(app.staticTexts["跑步记录"].waitForExistence(timeout: 10))
    }

    func testBlindHomeFallsBackToLastMonth() throws {
        let app = launchReturningRunner(period: "last")
        let summary = element(app, "blindHomeRunSummary")
        XCTAssertTrue(summary.waitForExistence(timeout: 20))
        let lastMonth = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: -1, to: Date()))
        let month = Calendar.current.component(.month, from: lastMonth)

        XCTAssertTrue(summary.label.contains("\(month)月跑了"), summary.label)
    }

    func testBlindHomeDefaultStartPlaceCarriesIntoBooking() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("performAccessibilityAudit 需要 iOS 17") }
        let app = launchReturningRunner(favorite: true)
        let row = element(app, "blindHomeStartPlaceRow")
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        // #817：收藏是资料库里的圆，读屏标签带「离你 X 公里」，按 identifier 找。
        let favorite = element(app, "blindStartPlaceFavorite_0")
        XCTAssertTrue(favorite.waitForExistence(timeout: 10))
        keepScreenshot(app, "idle-start-place-page")
        try audit(app)

        favorite.tap()
        XCTAssertTrue(favorite.waitForNonExistence(timeout: 10))
        XCTAssertEqual(element(app, "blindHomeStartPlaceRow").label, "从家附近操场出发")
        keepScreenshot(app, "idle-default-favorite")

        element(app, "blindRunnerHomeStartBookingButton").tap()
        XCTAssertTrue(waitForBookingScreen(app), "约跑页没起来")

        // 约跑页（v5 #821 起）进页就选中首页设的默认出发地点，不用再点（#905）。
        // 断约跑页上那句「家附近操场 · 见面点电话里再定」，不会被首页那行「从家附近操场出发」误判通过。
        // 按标签找：根视图的 identifier 盖掉了子元素的（#814）。
        let place = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "家附近操场 · ")).firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10), "约跑页进页没用上首页设的默认地点")
        keepScreenshot(app, "idle-booking-with-default")
    }

    /// #807：「添加常用地点」不再进约跑表单，进一页「使用当前定位 + 搜索 + 最近跑过的地点」。
    func testBlindHomeAddFavoriteOpensItsOwnPage() {
        let app = launchReturningRunner(favorite: true)
        let row = element(app, "blindHomeStartPlaceRow")
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let add = element(app, "blindHomeAddFavoritePlace")
        XCTAssertTrue(add.waitForExistence(timeout: 10))

        add.tap()

        XCTAssertTrue(app.navigationBars["添加常用地点"].waitForExistence(timeout: 10), "没进添加常用地点页")
        XCTAssertTrue(element(app, "blindFavoritePlaceUseCurrentLocation").waitForExistence(timeout: 5), "没有「使用当前定位」")
        XCTAssertFalse(element(app, "blindRunnerHomeStartBookingButton").exists)
        keepScreenshot(app, "favorite-place-add")

        // 用当前定位：不添加任何地点，直接回首页。
        element(app, "blindFavoritePlaceUseCurrentLocation").tap()
        XCTAssertTrue(element(app, "blindHomeStartPlaceRow").waitForExistence(timeout: 10), "选完没回首页")
    }

    /// #817：「全部 N 个常用地点 ›」进列表页，点一行设为默认并回首页。
    func testBlindHomeAllFavoritesListSetsTheDefault() {
        let app = launchReturningRunner(favorite: true)
        let row = element(app, "blindHomeStartPlaceRow")
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let all = element(app, "blindStartPlaceAllFavorites")
        XCTAssertTrue(all.waitForExistence(timeout: 10), "有收藏时没有「全部 N 个常用地点」")
        XCTAssertEqual(all.label, "全部 1 个常用地点")

        all.tap()

        XCTAssertTrue(app.navigationBars["常用地点"].waitForExistence(timeout: 10), "没进常用地点列表页")
        let favorite = element(app, "blindFavoritePlaceListRow_0")
        XCTAssertTrue(favorite.waitForExistence(timeout: 5))
        XCTAssertTrue(favorite.label.hasPrefix("家附近操场"), favorite.label)
        keepScreenshot(app, "favorite-place-list")

        favorite.tap()

        XCTAssertTrue(element(app, "blindHomeStartPlaceRow").waitForExistence(timeout: 10), "选完没回首页")
        XCTAssertEqual(element(app, "blindHomeStartPlaceRow").label, "从家附近操场出发")
    }

    func testBlindHomeIdleRowsReachableAtLargestText() {
        let app = launchBlindHome(
            emptyOrders: false,
            extraEnvironment: ["AIDRUN_UI_TEST_SEED_HOME_HISTORY": "this"],
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        XCTAssertTrue(element(app, "blindRunnerHomeStartBookingButton").waitForExistence(timeout: 20))
        keepScreenshot(app, "idle-ax5-top")
        let row = element(app, "blindHomeStartPlaceRow")
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            element(app, "blindRunnerHomeScrollView").swipeUp()
        }

        XCTAssertTrue(row.isHittable, "最大字号下出发地点行滚不出来")
        keepScreenshot(app, "idle-ax5-bottom")
    }

    /// 约跑页钟点胶囊在辅助功能字号下排 2 列（负责人 11-08 定）：4 列时字只能缩小，审计报「改不了字号」。
    /// 断言第 3 枚钟点落在第 1 枚下一行 —— 4 列时它们同一行，用例会红。
    /// 钟点随「现在几点」变（默认选第一个能约的时段，早上 8 点后「6:00」就不在了），所以不写死文案，按排列顺序取。
    func testBlindBookingTimeChipsUseTwoColumnsAtLargestText() {
        let app = launchBlindHome(
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        let start = element(app, "blindRunnerHomeStartBookingButton")
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        XCTAssertTrue(waitForBookingScreen(app), "约跑页没起来")

        let clockChips = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{1,2}:[0-9]{2}$"))
        let first = clockChips.element(boundBy: 0)
        let third = clockChips.element(boundBy: 2)
        for _ in 0..<8 where !(third.exists && third.isHittable) {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(
            first.exists && third.isHittable,
            "最大字号下钟点胶囊滚不出来（找到 \(clockChips.count) 枚；不到 3 枚时是当前时段快结束，换个钟点再跑）"
        )
        keepScreenshot(app, "booking-ax5-time-chips")

        XCTAssertGreaterThanOrEqual(
            third.frame.minY, first.frame.maxY, "「\(third.label)」和「\(first.label)」还在同一行：钟点胶囊没改成 2 列"
        )
    }

    // MARK: - 常用地点两页的整页审计（#1062 B 组：此前两条用例只断言功能）

    /// 亮 / 暗 / 最大字号三档。盲人端要测最大字号；暗色看灰字，最大字号看裁切。
    private static let favoritePlaceVariants: [(name: String, environment: [String: String], arguments: [String])] = [
        ("light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"], []),
        ("dark", ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"], []),
        ("ax5-light", ["AIDRUN_UI_TEST_COLOR_SCHEME": "light"],
         ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
    ]

    /// 首页「出发地点」行 → 出发地点面板，两页共用的前半段。
    private func openStartPlacePanel(_ app: XCUIApplication, variant: String) {
        let row = element(app, "blindHomeStartPlaceRow")
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 20), "\(variant)：首页没有出发地点行")
        row.tap()
    }

    /// 添加常用地点页（#807）：「使用当前定位 + 搜索 + 最近跑过的地点」。
    func testBlindHomeAddFavoritePlacePagePassesAudit() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("performAccessibilityAudit 需要 iOS 17") }
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        for variant in Self.favoritePlaceVariants {
            let app = launchBlindHome(
                emptyOrders: false,
                extraEnvironment: variant.environment.merging(
                    ["AIDRUN_UI_TEST_SEED_HOME_HISTORY": "this", "AIDRUN_UI_TEST_SEED_HOME_FAVORITE": "1"]
                ) { current, _ in current },
                extraArguments: variant.arguments
            )
            openStartPlacePanel(app, variant: variant.name)
            let add = element(app, "blindHomeAddFavoritePlace")
            for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeUp() }
            XCTAssertTrue(add.waitForExistence(timeout: 10), "\(variant.name)：面板里没有「添加常用地点」")
            add.tap()
            XCTAssertTrue(app.navigationBars["添加常用地点"].waitForExistence(timeout: 10), "\(variant.name)：没进添加常用地点页")
            XCTAssertTrue(
                element(app, "blindFavoritePlaceUseCurrentLocation").waitForExistence(timeout: 5),
                "\(variant.name)：没有「使用当前定位」"
            )
            waitUntilSettled(element(app, "blindFavoritePlaceUseCurrentLocation"))
            keepScreenshot(app, "favorite-place-add-\(variant.name)")
            try audit(app)
            app.terminate()
        }
    }

    /// 常用地点列表页（#817）。
    func testBlindHomeFavoritePlacesListPagePassesAudit() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("performAccessibilityAudit 需要 iOS 17") }
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        for variant in Self.favoritePlaceVariants {
            let app = launchBlindHome(
                emptyOrders: false,
                extraEnvironment: variant.environment.merging(
                    ["AIDRUN_UI_TEST_SEED_HOME_HISTORY": "this", "AIDRUN_UI_TEST_SEED_HOME_FAVORITE": "1"]
                ) { current, _ in current },
                extraArguments: variant.arguments
            )
            openStartPlacePanel(app, variant: variant.name)
            let all = element(app, "blindStartPlaceAllFavorites")
            for _ in 0..<6 where !(all.exists && all.isHittable) { app.swipeUp() }
            XCTAssertTrue(all.waitForExistence(timeout: 10), "\(variant.name)：有收藏时没有「全部 N 个常用地点」")
            all.tap()
            XCTAssertTrue(app.navigationBars["常用地点"].waitForExistence(timeout: 10), "\(variant.name)：没进常用地点列表页")
            let favorite = element(app, "blindFavoritePlaceListRow_0")
            XCTAssertTrue(favorite.waitForExistence(timeout: 5), "\(variant.name)：列表里没有第一行")
            waitUntilSettled(favorite)
            keepScreenshot(app, "favorite-place-list-\(variant.name)")
            try audit(app)
            app.terminate()
        }
    }
}
