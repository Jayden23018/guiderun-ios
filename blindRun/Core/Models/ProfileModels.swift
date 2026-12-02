import Foundation

// MARK: - Blind Runner Profile

struct BlindProfileResponse: Codable, Sendable {
    let name: String?
    let runningPace: String?
    let specialNeeds: String?
    /// 实名状态。2026-11-05 起视障跑者不再实名（#767），App 不读它；留着只为照契约解码。
    let verifyStatus: String?
    let visionLevel: String?
    /// 旧字段：只有 `guideDog = YES` 时为 true，**未提供也是 false**。读导盲犬请走 `guideDogStatus`。
    let hasGuideDog: Bool?
    /// 是否常带导盲犬，三值（后端 #800 / backend#773）。接成 `String?` 理由同 `VisionLevel` 上那段：
    /// 后端加值时整份档案不能解码失败。
    let guideDog: String?
    let tetherPreference: String?
    let chatPreference: String?
    let defaultPace: PacePreference?
    /// 写给陪跑员的引导偏好（≤80）。自由文本，陪跑员**接单后**才从订单详情看得到（`AGENTS.md` §8）。
    let guidePreferenceText: String?

    private enum CodingKeys: String, CodingKey {
        case name = "name"
        case runningPace
        case specialNeeds
        case verifyStatus
        case visionLevel
        case hasGuideDog
        case guideDog
        case tetherPreference
        case chatPreference
        case defaultPace
        case guidePreferenceText
    }

    init(
        name: String? = nil,
        runningPace: String? = nil,
        specialNeeds: String? = nil,
        verifyStatus: String? = nil,
        visionLevel: String? = nil,
        hasGuideDog: Bool? = nil,
        guideDog: String? = nil,
        tetherPreference: String? = nil,
        chatPreference: String? = nil,
        defaultPace: PacePreference? = nil,
        guidePreferenceText: String? = nil
    ) {
        self.name = name
        self.runningPace = runningPace
        self.specialNeeds = specialNeeds
        self.verifyStatus = verifyStatus
        self.visionLevel = visionLevel
        self.hasGuideDog = hasGuideDog
        self.guideDog = guideDog
        self.tetherPreference = tetherPreference
        self.chatPreference = chatPreference
        self.defaultPace = defaultPace
        self.guidePreferenceText = guidePreferenceText
    }

    /// 导盲犬的三值。`nil` = 这个版本认不出（或后端没给且旧字段不是 true）——
    /// 调用方保存时不带键，免得把认不出的值覆盖掉。
    var guideDogStatus: GuideDogStatus? {
        if let raw = guideDog?.nilIfBlank {
            return GuideDogStatus(rawValue: raw)
        }
        return hasGuideDog == true ? .yes : nil
    }
}

struct BlindProfileUpdateRequest: Codable, Sendable {
    let name: String?
    let runningPace: String?
    let specialNeeds: String?
    let visionLevel: String?
    /// `YES` / `NO` / `NOT_SPECIFIED`；不带键 = 保留原值，`NOT_SPECIFIED` = 撤回（契约 `BlindProfileUpdateRequest.guideDog`）。
    /// 旧入参 `hasGuideDog` 表达不了「未提供」，iOS 不再发它。
    let guideDog: String?
    let tetherPreference: String?
    let chatPreference: String?
    let defaultPace: PacePreference?
    /// 不带这个键 = 保留原值；空串 = 清空（契约 `BlindProfileUpdateRequest.guidePreferenceText`）。
    var guidePreferenceText: String? = nil

    /// 契约 `maxLength: 80`，按 UTF-16 计（口径同 `SupportTicketRequest.length(of:)`）。
    static let guidePreferenceMaxLength = 80

    private enum CodingKeys: String, CodingKey {
        case name = "name"
        case runningPace
        case specialNeeds
        case guidePreferenceText
        case visionLevel
        case guideDog
        case tetherPreference
        case chatPreference
        case defaultPace
    }
}

// MARK: - Volunteer Profile

struct VolunteerProfileResponse: Codable, Sendable {
    let name: String?
    let verificationStatus: String?
    let adminReviewStatus: String?
    let registrationStep: String?
    let canAcceptOrders: Bool?
    let isAvailable: Bool?
    let wantsDispatch: Bool?
    let availableTimeSlots: [VolunteerAvailableTimeSlot]?
    let acceptsGuideDog: Bool?
    let paceRange: PacePreference?

    private enum CodingKeys: String, CodingKey {
        case name = "name"
        case verificationStatus
        case adminReviewStatus
        case registrationStep
        case canAcceptOrders
        case isAvailable
        case wantsDispatch
        case availableTimeSlots
        case acceptsGuideDog
        case paceRange
    }

    init(
        name: String? = nil,
        verificationStatus: String? = nil,
        adminReviewStatus: String? = nil,
        registrationStep: String? = nil,
        canAcceptOrders: Bool? = nil,
        isAvailable: Bool? = nil,
        wantsDispatch: Bool? = nil,
        availableTimeSlots: [VolunteerAvailableTimeSlot]? = nil,
        acceptsGuideDog: Bool? = nil,
        paceRange: PacePreference? = nil
    ) {
        self.name = name
        self.verificationStatus = verificationStatus
        self.adminReviewStatus = adminReviewStatus
        self.registrationStep = registrationStep
        self.canAcceptOrders = canAcceptOrders
        self.isAvailable = isAvailable
        self.wantsDispatch = wantsDispatch
        self.availableTimeSlots = availableTimeSlots
        self.acceptsGuideDog = acceptsGuideDog
        self.paceRange = paceRange
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        verificationStatus = try container.decodeIfPresent(String.self, forKey: .verificationStatus)
        adminReviewStatus = try container.decodeIfPresent(String.self, forKey: .adminReviewStatus)
        registrationStep = try container.decodeIfPresent(String.self, forKey: .registrationStep)
        canAcceptOrders = try container.decodeIfPresent(Bool.self, forKey: .canAcceptOrders)
        wantsDispatch = try container.decodeIfPresent(Bool.self, forKey: .wantsDispatch)
        isAvailable = try container.decodeIfPresent(Bool.self, forKey: .isAvailable) ?? wantsDispatch
        availableTimeSlots = try container.decodeIfPresent([VolunteerAvailableTimeSlot].self, forKey: .availableTimeSlots)
        acceptsGuideDog = try container.decodeIfPresent(Bool.self, forKey: .acceptsGuideDog)
        paceRange = try container.decodeIfPresent(PacePreference.self, forKey: .paceRange)
    }
}

extension VolunteerProfileResponse {
    var isProfileCompleteForDispatch: Bool {
        guard let name, !name.trimmed.isEmpty else {
            return false
        }
        return true
    }

    var isCertificationApproved: Bool {
        verificationStatus?.lowercased() == "approved"
    }

    var isMainRegistrationCompleteWhenStatusUnavailable: Bool {
        let stepCode = registrationStep?.uppercased()
        return canAcceptOrders == true ||
            stepCode == "STEP_4_COMPLETED" ||
            stepCode == "STEP_4_TRAINING" ||
            verificationStatus?.lowercased() == "approved"
    }

    var isAdminReviewApprovedWhenAvailable: Bool {
        guard let adminReviewStatus = adminReviewStatus?.trimmed, !adminReviewStatus.isEmpty else {
            return true
        }
        return adminReviewStatus.lowercased() == "approved"
    }

    var hasManualDispatchOptIn: Bool {
        wantsDispatch ?? isAvailable ?? false
    }
}

struct VolunteerAvailableTimeSlot: Codable, Sendable {
    let dayOfWeek: String?
    let startTime: String?
    let endTime: String?
    /// 一次性时段：只在这一天（`yyyy-MM-dd`）；`nil` = 每周重复（后端 #564）。
    ///
    /// 🔴 **读的时候先看它，别只认 `dayOfWeek`** —— 一次性时段在响应里也带 `dayOfWeek`。
    /// 模型不认识它的版本，读进来再整体 PUT 回去，会把一次性时段静默改成每周重复（#353）。
    /// `nil` 编码时不写键，每周时段的请求体与以前逐字相同。
    var date: String? = nil

    /// 一次性时段且日期早于今天。后端不清理过期项（匹配时按日期自然失效），
    /// 契约要求列表自己过滤、整体 PUT 时别再传回去。
    /// `today` 是本机日历的 `yyyy-MM-dd`；字符串比较即日期比较（定长、零填充）。
    func isExpired(today: String = VolunteerAvailableTimeSlot.todayString()) -> Bool {
        guard let date = date?.nilIfBlank else { return false }
        return date < today
    }

    /// 只借 `calendar` 的时区，年月日一律按公历取：本机日历设成佛历 / 日本历时，
    /// `Calendar.current` 的年份不是公历年（佛历 2569 = 公历 2026），拼出来的串会被当成
    /// 公历日期发给后端（#455 按日期添加）、也会让过期比较整体错位。
    static func todayString(now: Date = Date(), calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

struct VolunteerProfileUpdateRequest: Codable, Sendable {
    let name: String?
    let isAvailable: Bool?
    let wantsDispatch: Bool?
    let availableTimeSlots: [VolunteerAvailableTimeSlot]?
    let acceptsGuideDog: Bool?
    let paceRange: PacePreference?

    private enum CodingKeys: String, CodingKey {
        case name = "name"
        case isAvailable
        case wantsDispatch
        case availableTimeSlots
        case acceptsGuideDog
        case paceRange
    }

    init(
        name: String? = nil,
        isAvailable: Bool? = nil,
        wantsDispatch: Bool? = nil,
        availableTimeSlots: [VolunteerAvailableTimeSlot]? = nil,
        acceptsGuideDog: Bool? = nil,
        paceRange: PacePreference? = nil
    ) {
        self.name = name
        self.isAvailable = isAvailable
        self.wantsDispatch = wantsDispatch ?? isAvailable
        self.availableTimeSlots = availableTimeSlots
        self.acceptsGuideDog = acceptsGuideDog
        self.paceRange = paceRange
    }
}

// MARK: - Emergency Contact

/// 联系人写请求。后端 `EmergencyContactRequest` 的 `name`/`phone` 都只有 `@Size`，没有
/// `@NotBlank`，`PUT` 是 PATCH 语义（传 null 保留旧值），所以这里保持可选。
/// 必填校验发生在 `POST` 的 Service 层（缺失时 400 `CONTACT_FIELD_REQUIRED`）。
///
/// `phone` 保持可选是刻意的，不要收紧：后端 DTO 注释写明「PUT 未传的字段保留原值，
/// 因此 name/phone 不加 @NotBlank」（`EmergencyContactRequest.java`）。
/// 掩码回填推断「未修改」那套技巧已随 `ProfileModule` 的重写删除——
/// v1.5.0 起后端返回明文手机号，脱敏只发生在展示层，
/// `EmergencyContactsViewModel` 的新增与更新都无条件回传完整手机号。
struct EmergencyContactRequest: Codable, Sendable {
    let name: String?
    let phone: String?
    let relationship: String?
    let isPrimary: Bool?
}

struct EmergencyContactResponse: Codable, Identifiable, Sendable {
    let id: Int64
    let name: String?
    let phone: String?
    let relationship: String?
    let isPrimary: Bool?
}

/// 紧急联系人的契约约束（后端 `EmergencyContactRequest` 字段长度 + 1~5 条数量限制）。
enum EmergencyContactRules {
    static let minCount = 1
    static let maxCount = 5
    static let maxNameLength = 50
    static let maxPhoneLength = 20
    static let maxRelationshipLength = 20
}

extension EmergencyContactResponse {
    /// 展示用脱敏。后端自 v1.5.0 起返回**明文**手机号，脱敏只发生在展示层：
    /// 不要把脱敏值写回输入框，更不要用"值没变=没修改"来推断请求体。
    var maskedPhone: String? {
        EmergencyContactResponse.maskPhone(phone)
    }

    static func maskPhone(_ rawValue: String?) -> String? {
        guard let rawValue, !rawValue.isEmpty else { return nil }
        let digits = rawValue.filter(\.isNumber)
        guard digits.count == 11 else { return rawValue }
        return "\(digits.prefix(3))****\(digits.suffix(4))"
    }

    /// 恰好一个主联系人时返回它；0 个或多个都返回 nil（不变量被破坏）。
    static func singlePrimary(in contacts: [EmergencyContactResponse]) -> EmergencyContactResponse? {
        let primaries = contacts.filter { $0.isPrimary == true }
        return primaries.count == 1 ? primaries[0] : nil
    }
}

// MARK: - Vision Level

/// 以下三个偏好枚举不做未知值兜底：它们在响应模型里一律接成 `String?`
/// （`BlindProfileResponse.visionLevel` / `.tetherPreference` / `.chatPreference`、
/// `OrderDetailResponse` 同名字段），从不作为枚举参与解码，只在展示层按 `rawValue` 转换。
/// 与 `PacePreference` / `RoutePreference` 的区别就在这里 —— 那两个是真的被解码成枚举的。
enum VisionLevel: String, Codable, CaseIterable, Sendable {
    case totalBlind = "TOTAL_BLIND"
    case lowVision = "LOW_VISION"
    /// 用户没提供（后端迁移 0056，`api_spec.yaml` `visionLevel`）。请求侧只在用户明确拒绝时显式传；
    /// 生产存量档案已全部回填成它。
    case notSpecified = "NOT_SPECIFIED"

    var displayName: String {
        switch self {
        case .totalBlind: return "全盲"
        case .lowVision: return "低视力"
        case .notSpecified: return "未提供"
        }
    }

    /// 志愿者侧的展示名。`nil` = 跑者没提供 ⇒ 调用方降级为「请当面与跑者确认」，
    /// 而不是显示「未提供」—— 后者对志愿者没有任何可操作信息。
    var escortDisplayName: String? {
        self == .notSpecified ? nil : displayName
    }

    /// 跑者没给视力状况：缺失、空白或 `NOT_SPECIFIED`。与 `TetherPreference.isUnprovided` 配对用。
    static func isUnprovided(_ raw: String?) -> Bool {
        isUnprovidedProfileValue(raw)
    }
}

// MARK: - Guide Dog

/// 是否常带导盲犬（后端 #800）。真相源是后端 `blind_profile.has_guide_dog` 可为 NULL，NULL 就是「不说」。
enum GuideDogStatus: String, CaseIterable, Sendable {
    case yes = "YES"
    case no = "NO"
    /// 用户没提供。新建档默认它；撤回 / 拒绝视力同意时显式发它。
    case notSpecified = "NOT_SPECIFIED"

    /// 资料页三选一的选项名（负责人 2026-10-19 定：有 / 没有 / 不说）。
    var profileOptionTitle: String {
        switch self {
        case .yes: return "有"
        case .no: return "没有"
        case .notSpecified: return "不说"
        }
    }
}

// MARK: - Tether Preference

enum TetherPreference: String, Codable, CaseIterable, Sendable {
    case tetherRope = "TETHER_ROPE"
    case armHold = "ARM_HOLD"
    case verbalOnly = "VERBAL_ONLY"

    var displayName: String {
        switch self {
        case .tetherRope: return "陪跑绳"
        case .armHold: return "搀扶"
        case .verbalOnly: return "仅语言引导"
        }
    }

    /// 「还没决定」的原始值（后端 #800 / backend#795，新建档默认）。**不做成 case**：
    /// 资料页 Picker 的「还没决定」是 `nil`，做成 case 会让 `allCases` 多出一个选项。
    static let notSpecifiedRawValue = "NOT_SPECIFIED"

    /// 跑者没给引导方式：缺失、空白或 `NOT_SPECIFIED`。陪跑员端与下单页的唯一判据。
    static func isUnprovided(_ raw: String?) -> Bool {
        isUnprovidedProfileValue(raw)
    }
}

/// 档案偏好字段「没给」：缺失、空白或 `NOT_SPECIFIED`（视力与引导方式在契约里用同一个词）。
/// 认不出的新值**不算** —— 那是「填了但这个版本不认识」。
private func isUnprovidedProfileValue(_ raw: String?) -> Bool {
    guard let raw = raw?.nilIfBlank else { return true }
    return raw == "NOT_SPECIFIED"
}

// MARK: - Chat Preference

enum ChatPreference: String, Codable, CaseIterable, Sendable {
    case preferChat = "PREFER_CHAT"
    case preferQuiet = "PREFER_QUIET"
    case noPreference = "NO_PREFERENCE"

    var displayName: String {
        switch self {
        case .preferChat: return "喜欢聊天"
        case .preferQuiet: return "偏好安静"
        case .noPreference: return "无偏好"
        }
    }
}
