import CoreLocation
import Foundation

/// 你所在的区或城市：编码和名字。
struct XinghuoPlace: Equatable {
    let adcode: String
    let name: String
}

/// 星火页卡片上看得见的字。一张卡对应一个范围。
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
    /// 本市 / 全国的排行条（设计稿 v3）。附近没有。
    var ranking: Ranking?
    /// 卡片底下那一行小字。
    var footer: String?

    struct Ranking: Equatable {
        let metric: XinghuoMetric
        let rows: [XinghuoRankRow]
        /// 完整排行（有人的全部区 / 省）。点「全部 N 个区 ›」后卡片列这些。
        let all: [XinghuoRankRow]
        /// 「全部 9 个区」「全部 20 个省份」。完整排行不比卡片上列的多时为 nil（只有 4 行或更少时不显示这个入口）。
        let showAllTitle: String?
        /// 条长按这个数算（排行第一名的人数）。
        let maxCount: Int
        let mine: String?
        let selected: String?
    }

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
/// 例外是附近那一档的陪跑员：后端 #1100 起，一个大格里不到 3 位就不显示，`nearby.volunteers == 0` 不等于附近没有人
/// （1 到 2 位也是 0），所以那里说「陪跑员还不多」，不说「还没有」。本市和全国照常计入，0 就是 0，仍说「还没有」。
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
                : "\(radius) 公里内陪跑员还不多",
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
            : "\(radius) 公里内陪跑员还不多"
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

    // MARK: - 本市（设计稿 v3：一句结论 + 前 4 个区的排行条）

    /// `mine` = 你所在的区（手机坐标对区界判断，`XinghuoChoropleth.district`）；`districtCount` = 本市一共几个区（来自区界，还没查到时为 nil）。
    static func cityCard(_ snapshot: XinghuoSnapshot, metric: XinghuoMetric, mine: XinghuoPlace?, selected: String?,
                         districtCount: Int?, hasLocation: Bool) -> XinghuoCard {
        guard let city = snapshot.city else {
            let (title, detail) = cityMissing(hasLocation: hasLocation)
            return XinghuoCard(eyebrow: "本市", number: nil, headline: title, detail: detail, rope: nil, tiles: [])
        }
        let ranking = XinghuoChoropleth.ranking(XinghuoChoropleth.districts(city), by: metric)
        let lit = ranking.count
        let eyebrow: String
        if let districtCount, districtCount >= lit, lit > 0 {
            eyebrow = "\(city.name) · \(districtCount) 个区里 \(lit) 个有\(metric.noun)"
        } else {
            eyebrow = lit > 0 ? "\(city.name) · \(lit) 个区有\(metric.noun)" : "\(city.name) · 本市"
        }
        return XinghuoCard(
            eyebrow: eyebrow,
            number: nil,
            headline: topText(ranking.first, metric: metric) ?? nobodyText(city, metric: metric),
            detail: mineText(mine, in: city, metric: metric) ?? (lit == 0 && metric == .runners ? runnerThresholdText : nil),
            rope: nil,
            tiles: [],
            ranking: ranking.isEmpty ? nil : XinghuoCard.Ranking(
                metric: metric,
                rows: XinghuoChoropleth.rows(ranking, limit: XinghuoChoropleth.cityRows, pinned: [mine?.adcode, selected]),
                all: ranking,
                showAllTitle: ranking.count > XinghuoChoropleth.cityRows ? "全部 \(ranking.count) 个区" : nil,
                maxCount: ranking[0].area.count(metric),
                mine: mine?.adcode,
                selected: selected
            ),
            footer: compactActivity(snapshot.activity)
        )
    }

    static func citySummary(_ snapshot: XinghuoSnapshot, metric: XinghuoMetric, mine: XinghuoPlace?, hasLocation: Bool) -> String {
        guard let city = snapshot.city else {
            let (title, detail) = cityMissing(hasLocation: hasLocation)
            return overlaySummary(title: title, detail: detail)
        }
        var first = tally(city.name, volunteers: city.volunteers, runners: city.runners)
        if let ratio = ratioText(city) { first += "，\(ratio)" }
        let ranking = XinghuoChoropleth.ranking(XinghuoChoropleth.districts(city), by: metric)
        let threshold = ranking.isEmpty && metric == .runners ? runnerThresholdText : nil
        return joined([first, topText(ranking.first, metric: metric), mineText(mine, in: city, metric: metric), threshold].compactMap { $0 })
    }

    // MARK: - 全国（设计稿 v3：已点亮几座城市、几个省份 + 前 5 个省的排行条）

    static func nationCard(_ snapshot: XinghuoSnapshot, metric: XinghuoMetric, selected: String?) -> XinghuoCard {
        let nation = snapshot.nation
        let provinces = XinghuoChoropleth.ranking(XinghuoChoropleth.provinces(nation.cities), by: metric)
        let mine = snapshot.city.map { XinghuoChoropleth.provinceCode($0.adcode) }
        return XinghuoCard(
            eyebrow: (["全国"] + [rankText(snapshot, provinces: provinces, metric: metric)].compactMap { $0 }).joined(separator: " · "),
            number: nil,
            headline: litText(snapshot, provinces: provinces.count, metric: metric, separator: " · "),
            detail: nil,
            rope: nil,
            tiles: [],
            ranking: provinces.isEmpty ? nil : XinghuoCard.Ranking(
                metric: metric,
                rows: XinghuoChoropleth.rows(provinces, limit: XinghuoChoropleth.nationRows, pinned: [mine, selected]),
                all: provinces,
                showAllTitle: provinces.count > XinghuoChoropleth.nationRows ? "全部 \(provinces.count) 个省份" : nil,
                maxCount: provinces[0].area.count(metric),
                mine: mine,
                selected: selected
            ),
            footer: "全国 \(nation.volunteers.formatted(.number)) 位陪跑员 · \(nation.runners.formatted(.number)) 位跑者"
        )
    }

    static func nationSummary(_ snapshot: XinghuoSnapshot, metric: XinghuoMetric) -> String {
        let nation = snapshot.nation
        let provinces = XinghuoChoropleth.ranking(XinghuoChoropleth.provinces(nation.cities), by: metric)
        return joined([
            tally("全国", volunteers: nation.volunteers, runners: nation.runners),
            litText(snapshot, provinces: provinces.count, metric: metric, separator: "、"),
            rankText(snapshot, provinces: provinces, metric: metric),
        ].compactMap { $0 })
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
    /// 后端附近一层的格子边长（米）：0.03°，约 3 公里（后端 #1100 起陪跑员和跑者同一套；此前陪跑员是 0.01°，约 1 公里）。
    static let nearbyGridMeters = 3000.0
    /// 「就在你身边」的距离（米）：半个格子对角线，3000 × √2 / 2 ≈ 2121 米。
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

    /// 「此刻 3 对正在同行 · 今天 9 对跑完」（本市卡片底下那一行，设计稿 v3 不带公里数）。
    private static func compactActivity(_ activity: XinghuoSnapshot.Activity) -> String {
        let now = activity.pairsRunning > 0 ? "此刻 \(activity.pairsRunning) 对正在同行" : "此刻没有人在同行"
        let today = activity.completedToday > 0 ? "今天 \(activity.completedToday) 对跑完" : "今天还没有跑完的"
        return "\(now) · \(today)"
    }

    /// `city` 为 null 时的说法。带了坐标仍是 null，是后端暂时归不到城市（高德调用失败、额度用完、坐标在国外等），
    /// 不是这座城市没有人 —— 没有人时后端给的是人数为 0 的城市，走 `cityCard` / `citySummary` 的「某某还没有陪跑员」。
    private static func cityMissing(hasLocation: Bool) -> (String, String) {
        hasLocation
            ? ("暂时查不到你在哪座城市", "过一会儿再来看看。全国的人数照常能看。")
            : ("还不知道你在哪座城市", "打开定位后，才能看到本市各区的人数。全国不需要定位。")
    }

    /// 「南山区陪跑员最多，22 位」。没有人时为 nil。
    private static func topText(_ top: XinghuoRankRow?, metric: XinghuoMetric) -> String? {
        top.map { "\($0.area.name)\(metric.noun)最多，\($0.area.count(metric)) 位" }
    }

    /// 排行里一个区也没有时的大字。全市有人、只是分不到区（东莞这类不设区的城市，或后端归不到区）时说全市的数，
    /// 不说「还没有」。跑者是 0 时不说「还没有跑者」（见 `tally`）。
    private static func nobodyText(_ city: XinghuoSnapshot.City, metric: XinghuoMetric) -> String {
        let count = metric == .volunteers ? city.volunteers : city.runners
        if count > 0 { return "\(city.name)一共 \(count) 位\(metric.noun)" }
        return metric == .volunteers ? "\(city.name)还没有陪跑员" : "\(city.name)的跑者人数暂不显示"
    }

    /// 「你在南山区，这里有 22 位陪跑员」。不知道你在哪个区时为 nil。
    private static func mineText(_ mine: XinghuoPlace?, in city: XinghuoSnapshot.City, metric: XinghuoMetric) -> String? {
        guard let mine else { return nil }
        let count = city.districts.first { $0.adcode == mine.adcode }.map { metric == .volunteers ? $0.volunteers : $0.runners } ?? 0
        if count > 0 { return "你在\(mine.name)，这里有 \(count) 位\(metric.noun)" }
        return metric == .volunteers ? "你在\(mine.name)，这里还没有陪跑员" : "你在\(mine.name)"
    }

    /// 「已点亮 24 座城市 · 20 个省份」。陪跑员看后端的 `citiesLit`（`cities` 可能暂时比它短，契约）；
    /// 跑者数列表里有跑者的城市。
    private static func litText(_ snapshot: XinghuoSnapshot, provinces: Int, metric: XinghuoMetric, separator: String) -> String {
        let nation = snapshot.nation
        switch metric {
        case .volunteers:
            guard nation.citiesLit > 0 else { return "全国还没有陪跑员" }
            return "已点亮 \(nation.citiesLit) 座城市\(separator)\(provinces) 个省份"
        case .runners:
            let cities = nation.cities.filter { $0.runners > 0 }.count
            guard cities > 0 else { return runnerThresholdText }
            return "跑者来自 \(cities) 座城市\(separator)\(provinces) 个省份"
        }
    }

    /// 「广东排第 1，深圳在城市里排第 3」：省份按当前这种人的省份合计排，城市按 `nation.cities` 里同一种人排。
    /// 不知道你在哪座城市、或那里还没有这种人时不说。
    private static func rankText(_ snapshot: XinghuoSnapshot, provinces: [XinghuoRankRow], metric: XinghuoMetric) -> String? {
        guard let city = snapshot.city else { return nil }
        let code = XinghuoChoropleth.provinceCode(city.adcode)
        guard let province = provinces.first(where: { $0.area.adcode == code }) else { return nil }
        var text = "\(province.area.name)排第 \(province.rank)"
        let cities = XinghuoChoropleth.ranking(snapshot.nation.cities.map {
            XinghuoAreaTotal(adcode: $0.adcode, name: $0.name, volunteers: $0.volunteers, runners: $0.runners)
        }, by: metric)
        if let row = cities.first(where: { $0.area.adcode == city.adcode }) {
            text += "，\(city.name)在城市里排第 \(row.rank)"
        }
        return text
    }

    /// 「每位跑者身边约有 4 位陪跑员」。陪跑员比跑者少时不说（「约有 0 位」听起来像没人）。
    private static func ratioText(_ city: XinghuoSnapshot.City) -> String? {
        guard city.runners > 0, city.volunteers >= city.runners else { return nil }
        let ratio = Int((Double(city.volunteers) / Double(city.runners)).rounded())
        return "每位跑者身边约有 \(ratio) 位陪跑员"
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

// MARK: - 排行的一行、胶囊、「全部」

extension XinghuoCopy {
    /// 读屏念一行：「第 1 名，南山区，22 位陪跑员，跑者 6 位，你在这里」。另一种人是 0 时：陪跑员说「还没有陪跑员」，
    /// 跑者不提（后端把不到 3 位压成 0，见 `tally`）。
    static func rowLabel(_ row: XinghuoRankRow, metric: XinghuoMetric, isMine: Bool) -> String {
        var parts = ["第 \(row.rank) 名", row.area.name, "\(row.area.count(metric)) 位\(metric.noun)"]
        let other = row.area.count(metric.other)
        if other > 0 {
            parts.append("\(metric.other.noun) \(other) 位")
        } else if metric.other == .volunteers {
            parts.append("还没有陪跑员")
        }
        if isMine { parts.append("你在这里") }
        return parts.joined(separator: "，")
    }

    /// 右上角两个胶囊（「陪跑员 86」「跑者 23」）。
    /// 数是 0 时只写「跑者」：本市的跑者不到 3 位时后端给 0（可能是一两位），不写、不念「跑者 0」。
    static func metricChip(_ metric: XinghuoMetric, count: Int) -> String {
        count > 0 ? "\(metric.noun) \(count.formatted(.number))" : metric.noun
    }

    static let collapseTitle = "收起"
    static let showAllHint = "轻点两下，在卡片里列出完整排行"

    static func metricChipHint(_ metric: XinghuoMetric) -> String {
        "轻点两下，排行换成\(metric.noun)"
    }

    /// 跑者为 0 时的说明（契约：不到服务端门槛，默认 3 位，给 0）。
    static let runnerThresholdText = "跑者不到 3 位的地方不单独显示人数"

    /// 本市 / 全国拖过、缩放过之后出现的按钮（backend#378）。
    static let resetCameraButton = "回到原位"
    static let resetCameraHint = "轻点两下，地图回到刚打开时的样子"
}
