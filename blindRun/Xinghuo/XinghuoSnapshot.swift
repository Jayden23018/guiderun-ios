import CoreLocation
import Foundation

/// `GET /api/xinghuo/snapshot` 的 `data`：星火页一屏要画的全部东西。两种角色返回同一形状。
///
/// 契约在 `Jayden23018/blind-run-backend#378` 2026-11-29 的评论（后端实现中）。
/// 口径（负责人 2026-11-29）：附近的陪跑员算最近 30 天活动过的；本市和全国陪跑员用审核通过的总数，
/// 跑者用注册总数。`activity` 的范围是请求者所在城市，拿不到城市时是全国。
///
/// 🔒 客户端拿不到任何个人坐标：`nearby.areas` 是服务端算好的网格中心加三档深浅，
/// 区和城市的坐标是那个区 / 那座城的代表点。地图上「正在同行的一对」由客户端按
/// `activity.pairsRunning` 画示意（`XinghuoRopes`），后端不下发进行中订单的位置。
struct XinghuoSnapshot: Codable, Equatable, Sendable {
    let generatedAt: String?
    /// 请求不带坐标时为 `null`。
    let nearby: Nearby?
    let activity: Activity
    /// 只在两种情况下为 `null`：请求没带坐标；或带了坐标但后端归不到城市（高德调用失败、额度用完、Redis 不可用、坐标在国外）。
    /// 两种情况页面说法不同，见 `XinghuoCopy.cityMissing`。所在城市没有人时**不是** `null`，
    /// 而是人数为 0、`rankInNation` 为 `null`、`districts` 为空的一座城市。
    let city: City?
    let nation: Nation

    struct Nearby: Codable, Equatable, Sendable {
        /// 先算 3 公里；陪跑员不足 3 位时后端改算 10 公里（契约）。
        let radiusKm: Double
        let volunteers: Int
        let runners: Int
        let areas: [Area]
    }

    struct Area: Codable, Equatable, Sendable {
        let lat: Double
        let lng: Double
        let kind: Kind
        /// 1…3 三档深浅，不是人数。越界的值按最近一档画。
        let level: Int

        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
        var clampedLevel: Int { min(max(level, 1), 3) }
    }

    enum Kind: Equatable, Sendable, Codable {
        case volunteer
        case runner
        /// 后端加了新值而客户端没跟上：这一片不画，整份响应照常解码（AGENTS.md 硬约束）。
        case unknown(String)

        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            switch raw {
            case "VOLUNTEER": self = .volunteer
            case "RUNNER": self = .runner
            default: self = .unknown(raw)
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .volunteer: try container.encode("VOLUNTEER")
            case .runner: try container.encode("RUNNER")
            case .unknown(let raw): try container.encode(raw)
            }
        }
    }

    struct Activity: Codable, Equatable, Sendable {
        let pairsRunning: Int
        let completedToday: Int
        let kmToday: Double
    }

    struct City: Codable, Equatable, Sendable {
        let name: String
        let adcode: String
        let volunteers: Int
        let runners: Int
        /// 本市在全国城市里排第几，按「陪跑员数 + 跑者数」排，跑者不到 3 位时按 0 算（不是只按陪跑员）。
        /// 本市没有人时为 `null`，也可能缺。
        let rankInNation: Int?
        let districts: [Region]

        enum CodingKeys: String, CodingKey { case name, adcode, volunteers, runners, rankInNation, districts }

        init(name: String, adcode: String, volunteers: Int, runners: Int, rankInNation: Int?, districts: [Region]) {
            self.name = name
            self.adcode = adcode
            self.volunteers = volunteers
            self.runners = runners
            self.rankInNation = rankInNation
            self.districts = districts
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            adcode = try container.decodeAdcode(forKey: .adcode)
            volunteers = try container.decode(Int.self, forKey: .volunteers)
            runners = try container.decode(Int.self, forKey: .runners)
            rankInNation = try container.decodeIfPresent(Int.self, forKey: .rankInNation)
            districts = try container.decodeIfPresent([Region].self, forKey: .districts) ?? []
        }
    }

    /// 一个区或一座城市。`lat` / `lng` 是它的代表点（GCJ-02），柱子立在这里。
    struct Region: Codable, Equatable, Sendable {
        let name: String
        let adcode: String
        let lat: Double
        let lng: Double
        let volunteers: Int
        let runners: Int

        enum CodingKeys: String, CodingKey { case name, adcode, lat, lng, volunteers, runners }

        init(name: String, adcode: String, lat: Double, lng: Double, volunteers: Int, runners: Int) {
            self.name = name
            self.adcode = adcode
            self.lat = lat
            self.lng = lng
            self.volunteers = volunteers
            self.runners = runners
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            adcode = try container.decodeAdcode(forKey: .adcode)
            lat = try container.decode(Double.self, forKey: .lat)
            lng = try container.decode(Double.self, forKey: .lng)
            volunteers = try container.decode(Int.self, forKey: .volunteers)
            runners = try container.decode(Int.self, forKey: .runners)
        }

        /// 没有人的区和城市只留底座、不立柱（设计稿「人少时」）。
        var isLit: Bool { volunteers > 0 || runners > 0 }
    }

    struct Nation: Codable, Equatable, Sendable {
        let volunteers: Int
        let runners: Int
        let citiesLit: Int
        let cities: [Region]
    }
}

private extension KeyedDecodingContainer {
    /// 契约没写 `adcode` 是字符串还是数字（高德行政区编码两种写法都常见）：两种都收，统一成字符串。
    func decodeAdcode(forKey key: Key) throws -> String {
        if let text = try? decode(String.self, forKey: key) { return text }
        return String(try decode(Int.self, forKey: key))
    }
}

/// 三个范围。原始值就是分段控件上的字。
enum XinghuoScope: Int, CaseIterable, Identifiable, Sendable {
    case nearby
    case city
    case nation

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .nearby: return "附近"
        case .city: return "本市"
        case .nation: return "全国"
        }
    }
}
