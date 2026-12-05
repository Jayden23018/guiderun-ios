import XCTest

/// 陪跑员 `IN_PROGRESS` 的页面在暗色下的整页审计（#1062 / #959 的收尾项）。
/// 有在途订单时打开 App 直接进跑步中页（`VolunteerInServiceView+Flow.runningPage`），订单页与跑步页是同一页，
/// 所以一条用例同时覆盖「陪跑员 IN_PROGRESS 订单页」与「陪跑员跑步页」两行。
/// 暗色求助红底白字（#1070 改为 `#CC372E`）正是在这一页上；亮色、横屏、AX3 的审计在
/// `testVolunteerRunningPageScreenshotsAndAuditInPortraitLandscapeAndAX3`。
extension AccessibilityAuditTests {

    @MainActor
    func testVolunteerRunningPageInDarkPassesAudit() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("performAccessibilityAudit 需要 iOS 17") }
        let variants: [(name: String, arguments: [String])] = [
            ("dark", []),
            ("dark-ax3", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]),
        ]
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        for variant in variants {
            let app = launchVolunteerHome(
                seedOrderStatus: "IN_PROGRESS",
                extraEnvironment: ["AIDRUN_UI_TEST_COLOR_SCHEME": "dark"],
                extraArguments: variant.arguments
            )
            let card = app.descendants(matching: .any)["volunteerRunningStatsCard"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 25), "\(variant.name)：冷启动没有直接进跑步中页")
            // 等 track 那一拍把数字填上，同亮色那条用例。
            sleep(2)
            attachScreenshot(app, name: "volunteer-running-\(variant.name)")
            try audit(app)
            app.terminate()
        }
    }
}
