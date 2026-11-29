import CoreLocation
import Foundation

/// 星火页卡片上看得见的字。一张卡对应一个范围（或点中的一根柱子）。
struct XinghuoCard: Equatable {
    enum Tone: Equatable {
        case volunteer
        case runner
    }

    struct Tile: Equatable {
        let label: String
        let value: Int
        let tone: Tone
    }

    /// 最上面一行小字（「以你为中心 · 3 公里内」）。
    let eyebrow: String
    /// 主角数字。`nil` = 这一档没有人，改显示 `headline`（不摆一个「0」，设计稿「人少时」）。
    let number: Int?
    /// 有数字时是数字后面的那半句（「位陪跑员在你身边」），没有数字时是整句。
    let headline: String
    let detail: String?
    /// 青色那一行（附近范围才有）：正在同行与今天跑完的。
    let rope: String?
    let tiles: [Tile]

    /// 卡片合成一个读屏元素时念的话：看得见的字原样连起来。
    var spokenLabel: String {
        let head = number.map { "\($0) \(headline)" } ?? headline
        let tileText = tiles.map { "\($0.label) \($0.value) 位" }
        return ([eyebrow, head] + [detail, rope].compactMap { $0 } + tileText).joined(separator: "，")
    }
}

/// 星火页全部文案。摘要句是页面第一个读屏元素，也是看不见屏幕的人得到的全部内容，
/// 所以每一句都要能脱离屏幕听懂：说清范围、人数、谁（设计稿 v2「读屏念什么」）。
///
/// 两端只差附近那一档的说法（设计稿「两端差别」）：陪跑员端「N 位陪跑员在你身边，还有 N 位跑者」，
/// 跑者端「N 位陪跑员愿意陪你跑，还有 N 位和你一样的跑者」。跑者端也提别的跑者（负责人 2026-11-29，
/// 改掉 2026-10-07「盲人端不提别的盲人」）。
///
/// 人数为 0 时不说「0 位」，改说「还没有」（设计稿「人少时」）。
enum XinghuoCopy {
    /// 后端先按这个半径算附近；陪跑员不够才放大（契约）。
    static let baseRadiusKm = 3.0

    static let loadingTitle = "正在看看身边"
    static let loadingDetail = "马上就好"
    static let failedTitle = "暂时看不到身边的情况"
    static let failedDetail = "网络可能不太好。你的预约和陪跑不受影响。"
    static let offlineTitle = "现在没有网络"
    static let offlineDetail = "连上网络后再看。你的预约和陪跑不受影响。"
    static let reloadButton = "重新加载"
    static let noLocationTitle = "还不知道你在哪"
    static let noLocationDetail = "打开定位后，才能告诉你附近和本市有多少陪跑员。全国不需要定位。"
    static let openSettingsButton = "去打开定位"

    static func overlaySummary(title: String, detail: String) -> String {
        "\(title)。\(detail)"
    }

    // MARK: - 附近

    /// `origin` 是请求时带的坐标，用来说「最密的一片在你哪个方向」。
    static func nearbyCard(_ snapshot: XinghuoSnapshot, nearby: XinghuoSnapshot.Nearby, role: UserRole,
                           origin: CLLocationCoordinate2D) -> XinghuoCard {
        let isVolunteer = role == .volunteer
        let radius = km(nearby.radiusKm)
        let widened = nearby.radiusKm > baseRadiusKm
        var detailParts: [String] = []
        if widened {
            detailParts.append("\(km(baseRadiusKm)) 公里内人还不多，已经帮你看到 \(radius) 公里")
        } else {
            if nearby.runners > 0 {
                detailParts.append(isVolunteer ? "附近还有 \(nearby.runners) 位跑者" : "附近还有 \(nearby.runners) 位和你一样的跑者")
            }
            if let direction = densestDirection(nearby.areas, from: origin) {
                detailParts.append(isVolunteer ? "最密的一片\(direction)" : "陪跑员最密的一片\(direction)")
            }
        }
        return XinghuoCard(
            eyebrow: "以你为中心 · \(radius) 公里内",
            number: nearby.volunteers > 0 ? nearby.volunteers : nil,
            headline: nearby.volunteers > 0
                ? (isVolunteer ? "位陪跑员在你身边" : "位陪跑员愿意陪你跑")
                : "\(radius) 公里内还没有陪跑员",
            detail: detailParts.isEmpty ? nil : detailParts.joined(separator: " · "),
            rope: activityLine(snapshot.activity, separator: " · "),
            tiles: snapshot.city.map { city in
                // 本市跑者是 0 时不出这一格：后端把不到 3 位压成 0，「0」会说错（见 `tally`）。
                [XinghuoCard.Tile(label: "本市陪跑员", value: city.volunteers, tone: .volunteer)]
                    + (city.runners > 0 ? [XinghuoCard.Tile(label: "本市跑者", value: city.runners, tone: .runner)] : [])
            } ?? []
        )
    }

    static func nearbySummary(_ snapshot: XinghuoSnapshot, nearby: XinghuoSnapshot.Nearby, role: UserRole,
                              origin: CLLocationCoordinate2D) -> String {
        let isVolunteer = role == .volunteer
        let radius = km(nearby.radiusKm)
        var first = nearby.volunteers > 0
            ? "\(radius) 公里内有 \(nearby.volunteers) 位陪跑员\(isVolunteer ? "" : "愿意陪你跑")"
            : "\(radius) 公里内还没有陪跑员"
        if nearby.runners > 0 {
            first += isVolunteer ? "，还有 \(nearby.runners) 位跑者" : "，还有 \(nearby.runners) 位和你一样的跑者"
        }
        var sentences = [first]
        if nearby.radiusKm > baseRadiusKm {
            sentences.append("附近人还不多")
        } else if let direction = densestDirection(nearby.areas, from: origin) {
            sentences.append(isVolunteer ? "最密的一片\(direction)" : "陪跑员最密的一片\(direction)")
        }
        sentences.append(activityLine(snapshot.activity, separator: "，"))
        if let city = snapshot.city {
            sentences.append(tally("本市", volunteers: city.volunteers, runners: city.runners))
        }
        return joined(sentences)
    }

    // MARK: - 本市

    static func cityCard(_ snapshot: XinghuoSnapshot, selected: XinghuoSnapshot.Region?, hasLocation: Bool) -> XinghuoCard {
        let tiles = [
            XinghuoCard.Tile(label: "全国陪跑员", value: snapshot.nation.volunteers, tone: .volunteer),
            XinghuoCard.Tile(label: "全国跑者", value: snapshot.nation.runners, tone: .runner),
        ]
        guard let city = snapshot.city else {
            let (title, detail) = cityMissing(hasLocation: hasLocation)
            return XinghuoCard(eyebrow: "本市", number: nil, headline: title, detail: detail, rope: nil, tiles: tiles)
        }
        if let district = selected {
            return regionCard(district, eyebrow: "\(city.name) · \(district.name)",
                              hint: "点别的柱子看其他区，点空白处回到全市", tiles: tiles)
        }
        let detail = [topDistrictText(city, separator: "最多，"), ratioText(city)].compactMap { $0 }
        return XinghuoCard(
            eyebrow: "\(city.name) · 本市",
            number: city.volunteers > 0 ? city.volunteers : nil,
            headline: city.volunteers > 0 ? "位陪跑员" : "\(city.name)还没有陪跑员",
            detail: detail.isEmpty ? nil : detail.joined(separator: " · "),
            rope: nil,
            tiles: tiles
        )
    }

    static func citySummary(_ snapshot: XinghuoSnapshot, hasLocation: Bool) -> String {
        guard let city = snapshot.city else {
            let (title, detail) = cityMissing(hasLocation: hasLocation)
            return overlaySummary(title: title, detail: detail)
        }
        var first = tally(city.name, volunteers: city.volunteers, runners: city.runners)
        if let ratio = ratioText(city) { first += "，\(ratio)" }
        var sentences = [first]
        if let top = topDistrictText(city, separator: "陪跑员最多，") { sentences.append(top) }
        return joined(sentences)
    }

    // MARK: - 全国

    static func nationCard(_ snapshot: XinghuoSnapshot, selected: XinghuoSnapshot.Region?) -> XinghuoCard {
        let nation = snapshot.nation
        var tiles = [XinghuoCard.Tile(label: "全国跑者", value: nation.runners, tone: .runner)]
        if let city = snapshot.city {
            tiles.append(XinghuoCard.Tile(label: "\(city.name)陪跑员", value: city.volunteers, tone: .volunteer))
        }
        if let city = selected {
            return regionCard(city, eyebrow: "全国 · \(city.name)",
                              hint: "点别的柱子看其他城市，点空白处回到全国", tiles: tiles)
        }
        return XinghuoCard(
            eyebrow: "全国 · 截至今天",
            number: nation.volunteers > 0 ? nation.volunteers : nil,
            headline: nation.volunteers > 0 ? "位陪跑员" : "全国还没有陪跑员",
            detail: ["已点亮 \(nation.citiesLit) 座城市", rankText(snapshot.city)].compactMap { $0 }.joined(separator: " · "),
            rope: nil,
            tiles: tiles
        )
    }

    static func nationSummary(_ snapshot: XinghuoSnapshot) -> String {
        let nation = snapshot.nation
        var first = tally("全国", volunteers: nation.volunteers, runners: nation.runners) + "，已点亮 \(nation.citiesLit) 座城市"
        if let rank = rankText(snapshot.city) { first += "，\(rank)" }
        return joined([first])
    }

    // MARK: - 读屏逐个听区和城市

    /// 地图对读屏隐藏。看得见的人点柱子看每个区 / 每座城市；读屏用户在卡片的「操作」里逐项听，轻点两下等同点那根柱子。
    /// 每一项念名字和人数，口径和摘要句一样（`tally`）：陪跑员为 0 说「还没有陪跑员」，跑者为 0 不提跑者。
    static func regionAction(_ region: XinghuoSnapshot.Region) -> String {
        tally(region.name, volunteers: region.volunteers, runners: region.runners)
    }

    /// 点中了一个区 / 一座城市之后多一项，等同点空白处。
    static func backToWholeAction(_ scope: XinghuoScope) -> String {
        scope == .nation ? "回到全国" : "回到全市"
    }

    /// 卡片上有这些操作时的提示。附近范围没有柱子，返回 `nil`。
    static func regionActionsHint(_ scope: XinghuoScope) -> String? {
        switch scope {
        case .nearby: return nil
        case .city: return "上下轻扫，逐个听各区的人数。轻点两下，看那个区"
        case .nation: return "上下轻扫，逐个听各城市的人数。轻点两下，看那座城市"
        }
    }

    // MARK: - 方向

    /// 「最密的一片在你西北方向」：取最深一档的陪跑员片区，多个同档时取它们的平均位置。
    /// 没有陪跑员片区时不说方向。离「你」不超过 `nearbyMeters` 时说「就在你身边」—— 这时说方向没有意义。
    static func densestDirection(_ areas: [XinghuoSnapshot.Area], from origin: CLLocationCoordinate2D) -> String? {
        let volunteers = areas.filter { $0.kind == .volunteer }
        guard let top = volunteers.map(\.clampedLevel).max() else { return nil }
        let densest = volunteers.filter { $0.clampedLevel == top }
        let lat = densest.map(\.lat).reduce(0, +) / Double(densest.count)
        let lng = densest.map(\.lng).reduce(0, +) / Double(densest.count)
        let north = (lat - origin.latitude) * metersPerDegreeLatitude
        let east = (lng - origin.longitude) * metersPerDegreeLatitude * cos(origin.latitude * .pi / 180)
        guard (north * north + east * east).squareRoot() > nearbyMeters else { return "就在你身边" }
        // 方位角：正北 0°，顺时针。每 45° 一个方向，正北落在 [-22.5°, 22.5°)。
        let bearing = (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        // 正方向加「正」字：「在你东方向」不顺口。
        let names = ["正北", "东北", "正东", "东南", "正南", "西南", "正西", "西北"]
        return "在你\(names[Int((bearing + 22.5) / 45) % 8])方向"
    }

    static let metersPerDegreeLatitude = 111_320.0
    /// 后端附近一层的格子边长（米）：0.01°，约 1 公里（契约）。
    static let nearbyGridMeters = 1000.0
    /// 「就在你身边」的距离（米）：半个格子对角线，1000 × √2 / 2 ≈ 707 米。
    /// 你站在一格里的任何位置，离这一格的中心都不超过它。所以最密那一格的中心在这个范围内时，
    /// 你很可能就在那一格里，说「在你东北方向」会说错。
    static let nearbyMeters = nearbyGridMeters * 2.0.squareRoot() / 2

    // MARK: - 共用

    static func km(_ value: Double) -> String {
        RunPlanFormat.kilometresValue(value)
    }

    private static func activityLine(_ activity: XinghuoSnapshot.Activity, separator: String) -> String {
        let now = activity.pairsRunning > 0 ? "此刻 \(activity.pairsRunning) 对正在同行" : "此刻没有人在同行"
        let today = activity.completedToday > 0
            ? "今天已有 \(activity.completedToday) 对跑完，共 \(km(activity.kmToday)) 公里"
            : "今天还没有跑完的"
        return now + separator + today
    }

    private static func regionCard(_ region: XinghuoSnapshot.Region, eyebrow: String, hint: String,
                                   tiles: [XinghuoCard.Tile]) -> XinghuoCard {
        XinghuoCard(
            eyebrow: eyebrow,
            number: region.volunteers > 0 ? region.volunteers : nil,
            headline: region.volunteers > 0 ? "位陪跑员" : "\(region.name)还没有陪跑员",
            detail: ((region.runners > 0 ? ["还有 \(region.runners) 位跑者"] : []) + [hint]).joined(separator: " · "),
            rope: nil,
            tiles: tiles
        )
    }

    /// `city` 为 null 时的说法。带了坐标仍是 null，是后端暂时归不到城市（高德调用失败、额度用完、坐标在国外等），
    /// 不是这座城市没有人 —— 没有人时后端给的是人数为 0 的城市，走 `cityCard` / `citySummary` 的「某某还没有陪跑员」。
    private static func cityMissing(hasLocation: Bool) -> (String, String) {
        hasLocation
            ? ("暂时查不到你在哪座城市", "过一会儿再来看看。全国的人数照常能看。")
            : ("还不知道你在哪座城市", "打开定位后，才能看到本市各区的人数。全国不需要定位。")
    }

    /// 陪跑员最多的那个区。全市没有陪跑员时不说。
    private static func topDistrictText(_ city: XinghuoSnapshot.City, separator: String) -> String? {
        guard let top = city.districts.max(by: { $0.volunteers < $1.volunteers }), top.volunteers > 0 else { return nil }
        return "\(top.name)\(separator)\(top.volunteers) 位"
    }

    /// 「每位跑者身边约有 4 位陪跑员」。陪跑员比跑者少时不说（「约有 0 位」听起来像没人）。
    private static func ratioText(_ city: XinghuoSnapshot.City) -> String? {
        guard city.runners > 0, city.volunteers >= city.runners else { return nil }
        let ratio = Int((Double(city.volunteers) / Double(city.runners)).rounded())
        return "每位跑者身边约有 \(ratio) 位陪跑员"
    }

    private static func rankText(_ city: XinghuoSnapshot.City?) -> String? {
        guard let city, let rank = city.rankInNation, city.volunteers > 0 else { return nil }
        return "\(city.name)排第 \(rank)"
    }

    /// 「深圳一共 86 位陪跑员、23 位跑者」。陪跑员是 0 时说「还没有陪跑员」，不念「0 位」。
    ///
    /// 跑者是 0 时**不提跑者**，不说「还没有跑者」：后端在本市和区县一级把不到 3 个实名跑者的数压成 0
    /// （backend#378 口径，防止反推出具体某个人），0 可能是「有一两位」。全国的跑者数是精确的，但同一个函数不区分。
    private static func tally(_ place: String, volunteers: Int, runners: Int) -> String {
        switch (volunteers > 0, runners > 0) {
        case (true, true): return "\(place)一共 \(volunteers) 位陪跑员、\(runners) 位跑者"
        case (true, false): return "\(place)一共 \(volunteers) 位陪跑员"
        case (false, true): return "\(place)还没有陪跑员，已有 \(runners) 位跑者"
        case (false, false): return "\(place)还没有陪跑员"
        }
    }

    private static func joined(_ sentences: [String]) -> String {
        sentences.joined(separator: "。") + "。"
    }
}
