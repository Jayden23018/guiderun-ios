import Foundation

/// 跑后记录用的显示格式器。和 `OrderDisplayHelpers.swift` 里的 `aidRunDisplay*` 同一套 locale 与写法，
/// 单放一个文件只是因为那个文件已超长。钟点直接用那边的 `aidRunDisplayClock`（「8:00」）：
/// 跑后记录原来另有一个补零的「08:00」，#849 起统一成不补零。
extension DateFormatter {
    /// 「9月20日 周六」，跑后记录列表与详情页用。
    static let aidRunDisplayMonthDayWeekday: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter
    }()
}
