import XCTest

extension ScreenTourTests {
    /// 三档字号对照（#790）：`TEST_RUNNER_AIDRUN_TOUR_CONTENT_SIZE=<UICTContentSizeCategory…>` 设了，
    /// runner 里就看得到 `AIDRUN_TOUR_CONTENT_SIZE`，同一批巡游用例换字号重跑。没设则原样返回。
    /// 值必须是真常量名（AX3 = `UICTContentSizeCategoryAccessibilityXL`），打错 UIKit 静默忽略，
    /// 所以要看截图确认字号真的变了（记忆 `ui-test-launch-arg-typo-passes-silently`）。
    /// 用例自带的字号参数（如 V09 的 AX5）会被换掉，不然三档里有一档恒为 AX5。
    static func applyTourContentSize(to arguments: [String]) -> [String] {
        guard let size = ProcessInfo.processInfo.environment["AIDRUN_TOUR_CONTENT_SIZE"], !size.isEmpty else {
            return arguments
        }
        let key = "-UIPreferredContentSizeCategoryName"
        var result: [String] = []
        var index = 0
        while index < arguments.count {
            if arguments[index] == key { index += 2; continue }
            result.append(arguments[index])
            index += 1
        }
        return result + [key, size]
    }
}
