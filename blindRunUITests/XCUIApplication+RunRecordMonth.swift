import XCTest

// 记录页先停到有记录的月份（#639）。
//
// Mock 的已完成单 #2 是「约 25 小时前」完成的（`MockAPIClient.seedDemoData`）。每月 1 号全天和 2 号 1 点前它落在上个月，
// 而记录页打开时选中的是本月。用例假定「这张单在本月」，就会在月初红：找不到行、汇总句不是「跑了 1 次」。
// Mock 没法把它永远放进本月：1 号 0:30 时本月只过了半小时，放不下一次跑步，又不能编一个未来的完成时间。
// 所以用例这一侧不假定月份：进记录页后，选中月份还没有记录就往前翻，翻到有记录的那个月为止。
extension XCUIApplication {
    /// 选中月份的汇总句写着「还没有」就点「上个月」，最多翻 `maxStepsBack` 次。返回实际往前翻了几个月（0 = 本月就有）。
    /// 汇总卡没出来时直接返回，由调用方原有的断言报错。
    @MainActor
    @discardableResult
    func showRunRecordMonthWithRecords(maxStepsBack: Int = 2, timeout: TimeInterval = 15) -> Int {
        let summary = descendants(matching: .any)["runRecordHistorySummary"].firstMatch
        let previousMonth = buttons["runRecordHistoryPreviousMonth"]
        // 切月时汇总卡先消失（加载占位），读到新月份的数据再出现。旧月份那句「还没有」不会被当成新月份的结果。
        let showsRecords = NSPredicate(format: "exists == true AND NOT (label CONTAINS %@)", "还没有")
        var stepsBack = 0
        while stepsBack < maxStepsBack {
            guard summary.waitForExistence(timeout: timeout), summary.label.contains("还没有"),
                  previousMonth.exists else { return stepsBack }
            previousMonth.tap()
            stepsBack += 1
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: showsRecords, object: summary)], timeout: timeout)
        }
        return stepsBack
    }
}
