import Foundation

// MARK: - String Helpers

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var nilIfBlank: String? {
        let value = trimmed
        return value.isEmpty ? nil : value
    }

    /// 掩码姓名的**朗读**形态：去掉占位星号。
    ///
    /// 后端下发的姓名一律掩码（`张*`，`NameMaskUtils.mask()`）。原样交给 VoiceOver 或 TTS
    /// 会念成**「张星号」**，而本 App 的读屏是外放的 —— 「星号」还会被听的人当成名字的一部分。
    /// 去掉星号**不泄露任何信息**：掩码之后剩下的本来就只有姓氏，星号只是个占位符号。
    ///
    /// ⚠️ **只用于朗读通道（`accessibilityLabel` / `speak`），屏幕上仍然原样显示 `张*`。**
    /// 可见文字去掉星号会让人以为拿到了全名。同一个字符串既上屏又被念时，要拆成两份
    /// 而不是就地去星号 —— `PartnerRowCard` 与 `BlindFavoriteVolunteersView` 的收藏播报
    /// 都是这么拆的。
    ///
    /// 全角 `＊` 一并去：后端换一次掩码实现就可能换符号，而漏掉的那一半不会有任何东西报警。
    var unmaskedForSpeech: String {
        replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "＊", with: "")
            .trimmed
    }

    /// 后端 `LocalDateTime` 的无时区时间串（`2026-08-04T11:40:42`），**可能带小数秒**
    /// （`2026-08-04T11:40:42.644571`）。凡是取自 `now()` 且没经过 DB round-trip 的字段都会带 ——
    /// 下单回执的 `createdAt` 一定带，`acceptedAt` / `recordedAt` / `triggeredAt` 同理
    /// （handoff 2026-08-04 后端实测）。
    ///
    /// 小数位数不固定（尾零被丢弃），所以不另配一个 `.SSSSSS` 格式器，直接截掉小数部分 ——
    /// 秒以下精度对展示和预约时间都没有意义。**但带时区偏移的串不能这么截**
    /// （`...42.644+08:00` 截完会差好几个小时），所以要求小数点后必须全是数字，
    /// 带偏移的交给调用方的 ISO8601 分支。
    ///
    /// 还可能**不带秒**（`2026-10-05T07:00`）：WS 载荷用 Java `LocalDateTime.toString()` 拼，
    /// 秒与小数秒都为 0 时它会省掉 `:00`。预约时刻几乎都是整分钟，所以 `NEW_ORDER.plannedStart`
    /// 几乎每条都是这个形状（后端 #542）。
    var backendLocalDate: Date? {
        let formatter = DateFormatter.aidRunBackendLocalDateTime
        if let date = formatter.date(from: self) { return date }
        if let date = DateFormatter.aidRunBackendLocalDateTimeWithoutSeconds.date(from: self) { return date }
        let parts = split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty, parts[1].allSatisfy(\.isNumber) else { return nil }
        return formatter.date(from: String(parts[0]))
    }

    /// 后端时间戳 → `Date`，三种形状依次试：无偏移的 `LocalDateTime`（后端默认形状）、
    /// 带小数秒的 ISO-8601、不带小数秒的 ISO-8601。
    ///
    /// 抽出来是给**要算时间差**的调用方用的（`blindRunnerWaitedText`）。此前这条链只长在
    /// `displayDateTime` 里，于是任何要算差值的地方都得自己再写一遍解析 ——
    /// `BlindOrderStatusViewModel.parseISO8601` 就是那样来的，它只认第三种形状。
    var backendTimestamp: Date? {
        backendLocalDate
            ?? ISO8601DateFormatter.aidRunFormatter.date(from: self)
            ?? ISO8601DateFormatter.aidRunInternetDateTime.date(from: self)
    }

    var displayDateTime: String {
        guard let date = backendTimestamp else { return self }
        return DateFormatter.aidRunDisplayDateTime.string(from: date)
    }
}

extension ISO8601DateFormatter {
    static let aidRunFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// 默认选项（`.withInternetDateTime`，不带小数秒）。缓存一份：这条解析每秒一拍的订单页闸门都会走到。
    static let aidRunInternetDateTime = ISO8601DateFormatter()
}

extension TimeZone {
    /// 后端把无偏移的 `LocalDateTime` 一律按北京时间解释（后端 `DemoApplication.java:51`，
    /// 契约「服务端时区固定 Asia/Shanghai」）。
    static let aidRunBackend = TimeZone(identifier: "Asia/Shanghai")!
}

extension Calendar {
    /// 判「后端说了算的钟点」（夜间窗口 `[22:00, 05:00)` 等）用它，不用 `.current`：
    /// 后端按北京时间的钟点判，设备在别的时区时拿本地钟点去判会差出整数小时。
    static let aidRunBackend: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .aidRunBackend
        return calendar
    }()
}

extension DateFormatter {
    /// 生成与解析**都**按北京时间。此前没设 `timeZone`，于是走设备时区：美西手机选「40 分钟后」，
    /// 发出去的串在后端看来是十几小时之前，下单回 400（#236）。
    static let aidRunBackendLocalDateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .aidRunBackend
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()

    /// 只用于**解析** Java `LocalDateTime.toString()` 在整分钟时省掉秒的形状，生成一律用上面那个。
    static let aidRunBackendLocalDateTimeWithoutSeconds: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .aidRunBackend
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter
    }()

    static let aidRunDisplayDateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    /// 只有钟点，配 `blindRunnerShortStartText` 的相对日期用。
    ///
    /// `H:mm` 而不是 `HH:mm`：设计稿的大字是「明天 7:00」不是「明天 07:00」。
    /// 补零在 52pt 上多出一个字符宽度，而那一行本来就要和地点行对齐。
    static let aidRunDisplayClock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "H:mm"
        return formatter
    }()

    /// 相对日期做不到时的退路（三天以后 / 已过去）。不含年份 —— 预约最远 7 天
    /// （后端 `APPOINTMENT_TOO_FAR`），跨年只在 12 月末那几天成立，而那时「1月2日」
    /// 也不会被误读成去年。
    static let aidRunDisplayMonthDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    /// 只到天，用于把列表按日期分节（积分明细）。与上面那个共用一套 locale 与写法，
    /// 不另起一个 `zh_Hans` 之类的标识符 —— 两个格式器给出不同的月份写法会很难发现。
    static let aidRunDisplayDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()
}
