import Foundation

// MARK: - 这一单要跑多远 / 什么配速

/// 「跑多远」与「配速」两行的文字。**一份实现给两个数据源共用** ——
/// 接单前吃派单载荷 `WSNewOrder`，接单后吃 `OrderDetailResponse`，而两边的字段名与语义
/// 逐字相同。各写一份的表现是「邀请屏说 5 公里、订单页说 5.0 公里」，没有任何东西会报警。
///
/// 🔴 **屏幕上和读屏里是同一句中文，不做两套。** 设计稿三格数据里的 `7'00"` 是视觉写法，
/// 而 VoiceOver 念 `'` 和 `"` 只会念出「撇」「引号」—— 对一个可能有低视力志愿者的界面，
/// 用一句两边都成立的中文比省两个字重要。
enum RunPlanFormat {
    /// 那行大字时间：「今天 7:00」「明天 7:00」「9月20日 7:00」。
    ///
    /// 从 `OrderDetailResponse.blindRunnerShortStartText` 提出来，理由与本枚举的其余成员相同：
    /// 陪跑员端的「邀请」屏吃的是派单载荷 `WSNewOrder`（那一刻拿不到 `OrderDetailResponse`，
    /// 后端对未接单的志愿者 `GET /api/orders/{id}` 恒 403），而两处要显示的是同一句话。
    /// 抄第二份的表现是「弹窗说明天 7:00、详情页说 9月18日 07:00」。
    ///
    /// 相对日期只做到后天 —— 再往后「第三天」相对哪一天不清楚，所以退回绝对日期。
    /// `now` 与 `calendar` 走参数是为了能被单测钉住跨午夜 / 跨月 / 跨年三个边界。
    static func shortStart(_ plannedStart: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let date = plannedStart?.nilIfBlank?.backendTimestamp else { return nil }
        let clock = DateFormatter.aidRunDisplayClock.string(from: date)
        // `dateComponents(_:from:to:)` 传两个**日初**而不是两个时刻：直接算时刻差会让
        // 「今天 23:00 → 明天 01:00」只差 2 小时而被判成同一天。
        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: date)
        guard let dayOffset = calendar.dateComponents([.day], from: today, to: target).day else {
            return "\(DateFormatter.aidRunDisplayMonthDay.string(from: date)) \(clock)"
        }
        switch dayOffset {
        case 0: return "今天 \(clock)"
        case 1: return "明天 \(clock)"
        case 2: return "后天 \(clock)"
        default:
            // 负数（已过去的预约）也走这里。**不说「昨天」** —— 那一态只会出现在
            // 已结束或异常的单上，而相对日期会让人以为还有事要做。
            return "\(DateFormatter.aidRunDisplayMonthDay.string(from: date)) \(clock)"
        }
    }

    /// 时段单（#806）的时间写法：「明天 6:00–11:00 之间」。屏幕与读屏同一句。
    ///
    /// 只在 `timeFlexible == true` 时用 —— 准点单用 `shortStart`。结束时间取后端的 `plannedEnd`，
    /// 不自己拿开始加时长（理由同 `plannedEndForAnnouncement`）。任一端解析不出 ⇒ `nil`，调用方退回 `shortStart`。
    static func flexibleWindow(
        start: String?, end: String?, now: Date = Date(), calendar: Calendar = .current
    ) -> String? {
        guard let startText = shortStart(start, now: now, calendar: calendar),
              let endDate = end?.nilIfBlank?.backendTimestamp else { return nil }
        return "\(startText)–\(DateFormatter.aidRunDisplayClock.string(from: endDate)) 之间"
    }

    /// 时段单上跑者「想几点左右开始」：「8:30 左右」。没填 ⇒ `nil`，那一行不渲染。
    static func preferredStart(_ preferred: String?) -> String? {
        guard let date = preferred?.nilIfBlank?.backendTimestamp else { return nil }
        return "\(DateFormatter.aidRunDisplayClock.string(from: date)) 左右"
    }

    /// 「5 公里」/「800 米」。`nil` = 用户没填 ⇒ **整行不渲染**，不写「未填写」。
    static func plannedDistance(meters: Int?) -> String? {
        plannedDistanceParts(meters: meters).map { "\($0.value) \($0.unit)" }
    }

    /// 同一个数的**拆分形态**，给邀请卡三格用：值 17pt、单位 10.5pt
    /// （storyboard-v3.html `.m3 b` 与 `.m3 b small` 是两个字号）。
    ///
    /// 🚩 **不是第二份实现** —— `plannedDistance(meters:)` 现在就是它拼起来的，
    /// 所以「邀请卡说 5 公里、详情页说 5.0 公里」这种漂移在结构上不可能发生。
    static func plannedDistanceParts(meters: Int?) -> (value: String, unit: String)? {
        guard let meters, meters > 0 else { return nil }
        guard meters >= 1000 else { return ("\(meters)", "米") }
        return (kilometresValue(Double(meters) / 1000), "公里")
    }

    /// 「每公里 6 分 30 秒」/「每公里 5 分 30 秒 到 6 分 30 秒」。
    ///
    /// 区间两端**成对出现或成对缺席**（契约逐字），所以只有两端都在才算数 ——
    /// 只拿到一端时退回定性档位，而不是把一端当成整个区间。
    /// 两者都没有时返回 `nil`：**不拿 `pacePreference` 反推一个秒数区间**，那是编数字。
    static func pace(minSecondsPerKm: Int?, maxSecondsPerKm: Int?, preference: PacePreference?) -> String? {
        if let minSecondsPerKm, let maxSecondsPerKm, minSecondsPerKm > 0, maxSecondsPerKm > 0 {
            let low = clock(seconds: min(minSecondsPerKm, maxSecondsPerKm))
            let high = clock(seconds: max(minSecondsPerKm, maxSecondsPerKm))
            return low == high ? "每公里 \(low)" : "每公里 \(low) 到 \(high)"
        }
        // `.unknown` 与 `.noPreference` 的 `displayName` 都是「无偏好」，而那不是信息 ——
        // 一行「配速：无偏好」只会占掉读屏用户一次划动。
        guard let preference, preference != .noPreference, preference != .unknown else { return nil }
        return preference.displayName
    }

    /// `390` → 「6 分 30 秒」；整分钟不念秒。
    private static func clock(seconds: Int) -> String {
        let minutes = seconds / 60
        let remainder = seconds % 60
        return remainder == 0 ? "\(minutes) 分" : "\(minutes) 分 \(remainder) 秒"
    }
}

extension OrderDetailResponse {
    var plannedDistanceText: String? { RunPlanFormat.plannedDistance(meters: plannedDistanceMeters) }

    var plannedPaceText: String? {
        RunPlanFormat.pace(
            minSecondsPerKm: paceMinSecondsPerKm,
            maxSecondsPerKm: paceMaxSecondsPerKm,
            preference: pacePreference
        )
    }
}

extension WSNewOrder {
    var plannedDistanceText: String? { RunPlanFormat.plannedDistance(meters: plannedDistanceMeters) }

    var plannedPaceText: String? {
        RunPlanFormat.pace(
            minSecondsPerKm: paceMinSecondsPerKm,
            maxSecondsPerKm: paceMaxSecondsPerKm,
            preference: pacePreference.flatMap(PacePreference.init(rawValue:))
        )
    }
}
