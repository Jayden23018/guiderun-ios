import CoreLocation
import Foundation

/// 固定样例：Mock 模式、预览和单测共用。**不是演示数据生成器**：没有随机、不进正式数据路径 ——
/// 正式版只吃接口响应，接口失败就是「加载失败」（`XinghuoViewModel`）。
///
/// 数字取设计稿 v2 的三档（`docs/ui/mockups/xinghuo-presence-20261129/design.html` 的 `N` 表）。
/// 区和城市的代表点是公开的大致中心，只用来摆柱子。
extension XinghuoSnapshot {
    enum SampleScale: String, CaseIterable {
        /// 刚上线：附近只有 2 位，后端已经放大到 10 公里。
        case sparse
        case medium
        case busy
    }

    /// `origin` = 请求坐标；`nil` 时 `nearby` 与 `city` 为 `null`（契约：不传坐标）。
    static func sample(_ scale: SampleScale = .medium, around origin: CLLocationCoordinate2D?) -> XinghuoSnapshot {
        let index = SampleScale.allCases.firstIndex(of: scale) ?? 1
        func pick<T>(_ values: [T]) -> T { values[index] }

        let nearby = origin.map { origin in
            Nearby(
                radiusKm: pick([10, 3, 3]),
                volunteers: pick([2, 12, 41]),
                runners: pick([1, 4, 13]),
                areas: sampleAreas(around: origin, count: pick([3, 10, 22]))
            )
        }
        let cityVolunteers = pick([9, 86, 412])
        // 九个区的占比和设计稿 v3 的 `SHARES` 一致，顺序同 `shenzhenDistricts`。契约：`districts` 只列有人的区。
        // 跑者少于后端门槛（3）时后端给 0，这里照做；陪跑员和跑者都是 0 的区不放进样例。
        let districtShares = [0.14, 0.03, 0.12, 0.26, 0.19, 0.09, 0.12, 0.02, 0.03]
        let districts = zip(shenzhenDistricts, districtShares).compactMap { district, share -> Region? in
            let volunteers = scale == .sparse && share < 0.1 ? 0 : Int((Double(cityVolunteers) * share).rounded())
            let rawRunners = Int((Double(volunteers) * 0.27).rounded())
            let runners = rawRunners >= 3 ? rawRunners : 0
            guard volunteers > 0 || runners > 0 else { return nil }
            return Region(name: district.name, adcode: district.adcode, lat: district.lat, lng: district.lng,
                          volunteers: volunteers, runners: runners)
        }
        let city = origin.map { _ in
            City(name: "深圳", adcode: "440300", volunteers: cityVolunteers, runners: pick([3, 23, 97]),
                 rankInNation: pick([6, 4, 3]), districts: districts)
        }
        let nationVolunteers = pick([146, 1204, 18650])
        let lit = pick([9, 24, 38])
        let cities = sampleCities.enumerated().map { offset, sample in
            let isLit = offset < lit || sample.name == "深圳"
            let volunteers = sample.name == "深圳"
                ? cityVolunteers
                : (isLit ? max(1, Int((Double(nationVolunteers) * Double(sample.weight * sample.weight) / 1040).rounded())) : 0)
            let rawRunners = Int((Double(volunteers) * 0.26).rounded())
            return Region(name: sample.name, adcode: sample.adcode, lat: sample.lat, lng: sample.lng,
                          volunteers: volunteers, runners: rawRunners >= 3 ? rawRunners : 0)
        }
        // 契约：`nation.cities` 只列有人的城市。
        .filter { $0.volunteers > 0 || $0.runners > 0 }
        return XinghuoSnapshot(
            generatedAt: "2026-11-29T09:41:00+08:00",
            nearby: nearby,
            activity: Activity(pairsRunning: pick([1, 3, 7]), completedToday: pick([4, 9, 20]), kmToday: pick([17, 43, 96])),
            city: city,
            nation: Nation(volunteers: nationVolunteers, runners: pick([39, 318, 4720]), citiesLit: lit, cities: cities)
        )
    }

    /// 线上刚开始时的样子（2026-11-30 真机）：深圳只有宝安、南山两个区有人，全国只有三座城市。
    /// 契约里 `city.districts`、`nation.cities` 只列有人的，所以别的区和省要靠区界、省界的全集画成灰色（backend#378 问题 2）。
    static func sampleFewPlaces(around origin: CLLocationCoordinate2D) -> XinghuoSnapshot {
        let districts = [
            Region(name: "宝安区", adcode: "440306", lat: 22.555, lng: 113.884, volunteers: 2, runners: 0),
            Region(name: "南山区", adcode: "440305", lat: 22.533, lng: 113.930, volunteers: 3, runners: 0),
        ]
        return XinghuoSnapshot(
            generatedAt: "2026-11-30T09:41:00+08:00",
            nearby: Nearby(radiusKm: 10, volunteers: 2, runners: 1, areas: sampleAreas(around: origin, count: 3)),
            activity: Activity(pairsRunning: 0, completedToday: 1, kmToday: 5),
            city: City(name: "深圳", adcode: "440300", volunteers: 5, runners: 0, rankInNation: 1, districts: districts),
            nation: Nation(volunteers: 9, runners: 0, citiesLit: 3, cities: [
                Region(name: "深圳", adcode: "440300", lat: 22.5, lng: 114.1, volunteers: 5, runners: 0),
                Region(name: "北京", adcode: "110000", lat: 39.9, lng: 116.4, volunteers: 3, runners: 0),
                Region(name: "成都", adcode: "510100", lat: 30.7, lng: 104.1, volunteers: 1, runners: 0),
            ])
        )
    }

    /// 网格中心按固定偏移（米）摆在 `origin` 周围。偏移按 1000 米取整，只是样例；后端真实格子约 3 公里（#1100 起陪跑员和跑者同一套，
    /// 陪跑员格子的 `level` 只会是 2 或 3）。
    private static func sampleAreas(around origin: CLLocationCoordinate2D, count: Int) -> [Area] {
        let offsets: [(east: Double, north: Double, kind: Kind, level: Int)] = [
            (-2000, 2000, .volunteer, 3), (-3000, 1000, .volunteer, 2), (1000, 0, .volunteer, 2),
            (3000, -2000, .runner, 1), (0, -3000, .volunteer, 2), (2000, 3000, .volunteer, 2),
            (-1000, -1000, .runner, 2), (4000, 1000, .volunteer, 2), (-4000, -2000, .volunteer, 2),
            (-1000, 4000, .runner, 1), (3000, -4000, .volunteer, 3), (-5000, 0, .volunteer, 2),
            (5000, 3000, .runner, 1), (1000, 5000, .volunteer, 2), (-3000, -4000, .volunteer, 2),
            (6000, -1000, .volunteer, 2), (-6000, 3000, .runner, 1), (0, 6000, .volunteer, 2),
            (4000, 5000, .volunteer, 2), (-2000, -6000, .runner, 2), (6000, 4000, .volunteer, 2),
            (-5000, 5000, .volunteer, 2),
        ]
        let latStep = 1 / XinghuoCopy.metersPerDegreeLatitude
        let lngStep = latStep / max(cos(origin.latitude * .pi / 180), 0.1)
        return offsets.prefix(count).map { offset in
            Area(lat: origin.latitude + offset.north * latStep, lng: origin.longitude + offset.east * lngStep,
                 kind: offset.kind, level: offset.level)
        }
    }

    private static let shenzhenDistricts: [(name: String, adcode: String, lat: Double, lng: Double)] = [
        ("宝安区", "440306", 22.555, 113.884), ("光明区", "440311", 22.749, 113.936),
        ("龙华区", "440309", 22.697, 114.045), ("南山区", "440305", 22.533, 113.930),
        ("福田区", "440304", 22.541, 114.055), ("罗湖区", "440303", 22.548, 114.131),
        ("龙岗区", "440307", 22.721, 114.247), ("盐田区", "440308", 22.557, 114.236),
        ("坪山区", "440310", 22.708, 114.346),
    ]

    /// 名字、行政区编码、经纬度、热度（1…9，只用来分样例人数）。顺序决定「人少」时先点亮哪几座。
    private static let sampleCities: [(name: String, adcode: String, lng: Double, lat: Double, weight: Int)] = [
        ("北京", "110000", 116.4, 39.9, 9), ("上海", "310000", 121.5, 31.2, 9), ("广州", "440100", 113.3, 23.1, 8),
        ("深圳", "440300", 114.1, 22.5, 8), ("成都", "510100", 104.1, 30.7, 7), ("杭州", "330100", 120.2, 30.3, 7),
        ("武汉", "420100", 114.3, 30.6, 6), ("西安", "610100", 108.9, 34.3, 6), ("重庆", "500000", 106.5, 29.6, 6),
        ("南京", "320100", 118.8, 32.1, 6), ("天津", "120000", 117.2, 39.1, 5), ("郑州", "410100", 113.6, 34.7, 5),
        ("长沙", "430100", 113.0, 28.2, 5), ("苏州", "320500", 120.6, 31.3, 5), ("沈阳", "210100", 123.4, 41.8, 4),
        ("济南", "370100", 117.0, 36.7, 4), ("青岛", "370200", 120.4, 36.1, 4), ("厦门", "350200", 118.1, 24.5, 4),
        ("合肥", "340100", 117.3, 31.9, 4), ("哈尔滨", "230100", 126.6, 45.8, 3), ("长春", "220100", 125.3, 43.9, 3),
        ("福州", "350100", 119.3, 26.1, 3), ("昆明", "530100", 102.7, 25.0, 3), ("太原", "140100", 112.5, 37.9, 3),
        ("石家庄", "130100", 114.5, 38.0, 3), ("南昌", "360100", 115.9, 28.7, 3), ("大连", "210200", 121.6, 38.9, 3),
        ("贵阳", "520100", 106.7, 26.6, 2), ("南宁", "450100", 108.3, 22.8, 2), ("兰州", "620100", 103.8, 36.1, 2),
        ("海口", "460100", 110.3, 20.0, 1), ("乌鲁木齐", "650100", 87.6, 43.8, 1), ("拉萨", "540100", 91.1, 29.7, 1),
        ("呼和浩特", "150100", 111.7, 40.8, 1), ("银川", "640100", 106.3, 38.5, 1), ("西宁", "630100", 101.8, 36.6, 1),
    ]
}
