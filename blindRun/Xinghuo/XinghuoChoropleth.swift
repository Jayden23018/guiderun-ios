import CoreLocation
import Foundation

// 星火页「本市」「全国」的分档上色（设计稿 v3，负责人 2026-11-30 定稿）：区和省按人数分四档上色，排行条给出精确数。
// 这里只有纯逻辑（分档、省份汇总、点在区内、排行取几名），不碰 UIKit / SwiftUI，单测和 Mac 渲染脚本都能直接用。
// 参照实现是设计稿 `docs/ui/mockups/xinghuo-city-nation-20261130/index.html` 里的 JS（`tier`、`inPoly`、`prov`）。

/// 地图和排行看哪一种人：右上角两个胶囊「陪跑员 N」「跑者 N」切换（负责人 2026-11-30 第 3 条）。
enum XinghuoMetric: String, CaseIterable, Sendable {
    case volunteers
    case runners

    var noun: String { self == .volunteers ? "陪跑员" : "跑者" }

    /// 排行右侧那一列小字显示的另一种人。
    var other: XinghuoMetric { self == .volunteers ? .runners : .volunteers }
}

/// 一个区或一个省的人数（省份由客户端把同省城市相加）。
struct XinghuoAreaTotal: Equatable, Sendable {
    let adcode: String
    let name: String
    let volunteers: Int
    let runners: Int

    func count(_ metric: XinghuoMetric) -> Int { metric == .volunteers ? volunteers : runners }
}

/// 排行里的一行。
struct XinghuoRankRow: Equatable, Sendable {
    let rank: Int
    let area: XinghuoAreaTotal
}

/// 一个区或一个省的边界（GCJ-02，来自高德行政区查询，存本机）。
///
/// 每个环存成 `[lng0, lat0, lng1, lat1, …]`：一个省几千个点，扁平数组比对象数组省一半以上的落盘体积。
/// 多个环按奇偶规则算（岛和飞地是另外的环，湖心的洞也是），和画图时的 `eoFill` 一致。
struct XinghuoBoundary: Codable, Equatable, Sendable {
    let adcode: String
    let name: String
    /// 高德给的中心点（政府驻地）。区名写不进轮廓里时退回这里。
    let centerLat: Double
    let centerLng: Double
    let rings: [[Double]]

    var center: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: centerLat, longitude: centerLng) }

    /// 点在不在这个区里（射线法，奇偶规则）。
    func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let x = coordinate.longitude
        let y = coordinate.latitude
        var inside = false
        for ring in rings {
            let count = ring.count / 2
            guard count >= 3 else { continue }
            var j = count - 1
            for i in 0..<count {
                let xi = ring[2 * i], yi = ring[2 * i + 1]
                let xj = ring[2 * j], yj = ring[2 * j + 1]
                if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi {
                    inside.toggle()
                }
                j = i
            }
        }
        return inside
    }

    /// 名字写在哪：最大那一块的面积重心；重心落在区外（月牙形、U 形的区）时用高德的中心点。
    var labelCoordinate: CLLocationCoordinate2D { labelCoordinate(near: nil) }

    /// 你站在这个区里时，名字写在你站的那一块：龙岗区被坪山隔成两块，你在北边那块时名字不该写到大鹏半岛上（那里可能在画外）。
    func labelCoordinate(near coordinate: CLLocationCoordinate2D?) -> CLLocationCoordinate2D {
        guard let block = block(containing: coordinate), let centroid = Self.centroid(block) else { return center }
        return contains(centroid) ? centroid : center
    }

    var bounds: XinghuoBounds? { XinghuoBounds.enclosing([self]) }

    /// 取景用的那一块的外接框：你站的那一块；不知道你在哪一块时取最大的。不按整个区取：
    /// 南山区带着内伶仃岛，龙岗区被坪山隔成两块，按整个区取景会偏到海上或别的区。
    func blockBounds(containing coordinate: CLLocationCoordinate2D?) -> XinghuoBounds? {
        block(containing: coordinate).flatMap { XinghuoBounds.enclosing([single($0)]) }
    }

    /// 你站的那一块（环）；你不在这个区里、或不知道你在哪时是最大的那一块。
    /// 每个区、每个省每次重画都会走到这里，所以只有你真在这个区里时才逐块找，其余只取一次最大值。
    private func block(containing coordinate: CLLocationCoordinate2D?) -> [Double]? {
        let largest = rings.max(by: { abs(Self.area($0)) < abs(Self.area($1)) })
        guard let coordinate, contains(coordinate) else { return largest }
        // 面积从大到小找：洞（环套环）比外面那一圈小，先碰到的是外圈。
        let ordered = rings.sorted { abs(Self.area($0)) > abs(Self.area($1)) }
        return ordered.first { single($0).contains(coordinate) } ?? largest
    }

    private func single(_ ring: [Double]) -> XinghuoBoundary {
        XinghuoBoundary(adcode: adcode, name: name, centerLat: centerLat, centerLng: centerLng, rings: [ring])
    }

    /// 有向面积（度²），只用来比大小和求重心。
    static func area(_ ring: [Double]) -> Double {
        let count = ring.count / 2
        guard count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<count {
            let j = (i + 1) % count
            sum += ring[2 * i] * ring[2 * j + 1] - ring[2 * j] * ring[2 * i + 1]
        }
        return sum / 2
    }

    static func centroid(_ ring: [Double]) -> CLLocationCoordinate2D? {
        let count = ring.count / 2
        let area = area(ring)
        guard count >= 3, abs(area) > 1e-12 else { return nil }
        var cx = 0.0, cy = 0.0
        for i in 0..<count {
            let j = (i + 1) % count
            let cross = ring[2 * i] * ring[2 * j + 1] - ring[2 * j] * ring[2 * i + 1]
            cx += (ring[2 * i] + ring[2 * j]) * cross
            cy += (ring[2 * i + 1] + ring[2 * j + 1]) * cross
        }
        return CLLocationCoordinate2D(latitude: cy / (6 * area), longitude: cx / (6 * area))
    }

    // MARK: - 高德边界字符串 → 环

    /// 高德 `AMapDistrict.polylines`：每个字符串是一段 `lng,lat;lng,lat;…`，一个字符串里还可能用 `|` 隔开多个环。
    /// 解析时顺带抽稀（`tolerance` 度，Douglas-Peucker），抽稀后不足 4 个点、或外接框比 3 倍容差还小的环丢掉（看不见的小岛）。
    static func rings(fromAMap polylines: [String], tolerance: Double) -> [[Double]] {
        polylines
            .flatMap { $0.split(separator: "|") }
            .compactMap { text -> [Double]? in
                var ring: [Double] = []
                for pair in text.split(separator: ";") {
                    let parts = pair.split(separator: ",")
                    guard parts.count == 2, let lng = Double(parts[0]), let lat = Double(parts[1]) else { continue }
                    ring.append(lng)
                    ring.append(lat)
                }
                let simplified = simplify(ring, tolerance: tolerance)
                guard simplified.count >= 8 else { return nil }
                let xs = stride(from: 0, to: simplified.count, by: 2).map { simplified[$0] }
                let ys = stride(from: 1, to: simplified.count, by: 2).map { simplified[$0] }
                guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(),
                      max(maxX - minX, maxY - minY) >= tolerance * 3 else { return nil }
                return simplified
            }
    }

    /// Douglas-Peucker 抽稀（迭代版，几万个点不会爆栈）。首尾两点一定保留。
    static func simplify(_ ring: [Double], tolerance: Double) -> [Double] {
        let count = ring.count / 2
        guard count > 2, tolerance > 0 else { return ring }
        var keep = [Bool](repeating: false, count: count)
        keep[0] = true
        keep[count - 1] = true
        var stack = [(0, count - 1)]
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            let ax = ring[2 * first], ay = ring[2 * first + 1]
            let bx = ring[2 * last], by = ring[2 * last + 1]
            let dx = bx - ax, dy = by - ay
            let length = (dx * dx + dy * dy).squareRoot()
            var farthest = first
            var distance = 0.0
            for i in (first + 1)..<last {
                let px = ring[2 * i], py = ring[2 * i + 1]
                let d = length > 0 ? abs(dy * px - dx * py + bx * ay - by * ax) / length
                                   : ((px - ax) * (px - ax) + (py - ay) * (py - ay)).squareRoot()
                if d > distance {
                    distance = d
                    farthest = i
                }
            }
            if distance > tolerance {
                keep[farthest] = true
                stack.append((first, farthest))
                stack.append((farthest, last))
            }
        }
        var result: [Double] = []
        for i in 0..<count where keep[i] {
            result.append(ring[2 * i])
            result.append(ring[2 * i + 1])
        }
        return result
    }
}

extension XinghuoBounds {
    /// 一组边界的外接框。没有点时为 nil。
    static func enclosing(_ boundaries: [XinghuoBoundary]) -> XinghuoBounds? {
        var minLng = Double.infinity, maxLng = -Double.infinity, minLat = Double.infinity, maxLat = -Double.infinity
        for ring in boundaries.flatMap(\.rings) {
            for i in stride(from: 0, to: ring.count - 1, by: 2) {
                minLng = min(minLng, ring[i])
                maxLng = max(maxLng, ring[i])
                minLat = min(minLat, ring[i + 1])
                maxLat = max(maxLat, ring[i + 1])
            }
        }
        guard minLng.isFinite else { return nil }
        return XinghuoBounds(minLng: minLng, maxLng: maxLng, minLat: minLat, maxLat: maxLat)
    }
}

enum XinghuoChoropleth {
    /// 四档，0 是灰色（没有人）。
    static let tierCount = 4
    /// 本市排行列几个区、全国列几个省（本市是设计稿 v3；全国 2026-12-01 从 5 行减到 3 行，把高度让给地图）。
    static let cityRows = 4
    static let nationRows = 3

    /// `档 = ceil(人数 / 当前范围内最大值 × 4)`，0 人是 0 档（调度会话定的规则）。按本范围最大值分档，人少时也有深浅。
    static func tier(_ count: Int, max maximum: Int) -> Int {
        guard count > 0, maximum > 0 else { return 0 }
        let raw = Int((Double(count) / Double(maximum) * Double(tierCount)).rounded(.up))
        return min(tierCount, max(1, raw))
    }

    /// 省级行政区编码的前两位（深圳 440300 → 44）。直辖市的城市编码本身就是省级（110000 → 11）。
    static func provinceCode(_ adcode: String) -> String { String(adcode.prefix(2)) }

    /// 把同省城市相加成省份人数（负责人定：省份人数由客户端相加，接口不改）。
    /// 名字取 `provinceNames` 的简称；表里没有的编码（不该发生）退回编码本身，不丢人数。
    static func provinces(_ cities: [XinghuoSnapshot.Region]) -> [XinghuoAreaTotal] {
        var sums: [String: (volunteers: Int, runners: Int)] = [:]
        var order: [String] = []
        for city in cities {
            let code = provinceCode(city.adcode)
            if sums[code] == nil { order.append(code) }
            sums[code, default: (0, 0)].volunteers += city.volunteers
            sums[code, default: (0, 0)].runners += city.runners
        }
        return order.map { code in
            XinghuoAreaTotal(adcode: code, name: provinceNames[code] ?? code,
                             volunteers: sums[code]?.volunteers ?? 0, runners: sums[code]?.runners ?? 0)
        }
    }

    static func districts(_ city: XinghuoSnapshot.City) -> [XinghuoAreaTotal] {
        city.districts.map { XinghuoAreaTotal(adcode: $0.adcode, name: $0.name, volunteers: $0.volunteers, runners: $0.runners) }
    }

    /// 按 `metric` 从多到少排，0 人的不进排行。并列同名次（「1、2、2、4」），和后端 `rankInNation` 同一种排法。
    /// 人数相同时按原顺序（后端给的顺序）排，同一份数据每次排出来一样。
    static func ranking(_ areas: [XinghuoAreaTotal], by metric: XinghuoMetric) -> [XinghuoRankRow] {
        let sorted = areas.enumerated()
            .filter { $0.element.count(metric) > 0 }
            .sorted { lhs, rhs in
                let a = lhs.element.count(metric), b = rhs.element.count(metric)
                return a != b ? a > b : lhs.offset < rhs.offset
            }
            .map(\.element)
        var rows: [XinghuoRankRow] = []
        for (index, area) in sorted.enumerated() {
            let rank = index > 0 && rows[index - 1].area.count(metric) == area.count(metric) ? rows[index - 1].rank : index + 1
            rows.append(XinghuoRankRow(rank: rank, area: area))
        }
        return rows
    }

    /// 卡片上列哪几行：前 `limit` 名；`pinned`（你所在的区 / 省、点中的那个）不在前几名时固定放在最后几行
    /// （负责人第 4 条：用户所在的省不在前几名时固定放最后一行）。点中一个区时你那一行也要留着，所以可以钉几个。
    /// 顶掉的是排在最后、又没被钉住的行；`pinned` 不在排行里（那里没有人）时不加。结果按名次排。
    static func rows(_ ranking: [XinghuoRankRow], limit: Int, pinned: [String?]) -> [XinghuoRankRow] {
        let codes = pinned.compactMap { $0 }
        var rows = Array(ranking.prefix(limit))
        let missing = ranking.filter { row in codes.contains(row.area.adcode) && !rows.contains(row) }
        for row in missing.prefix(limit) {
            guard let victim = rows.lastIndex(where: { !codes.contains($0.area.adcode) }) else { break }
            rows.remove(at: victim)
            rows.append(row)
        }
        // 按排行里的先后排（`ranking` 已按名次排好，并列时保持原顺序）。
        return ranking.filter { rows.contains($0) }
    }

    /// 你在哪个区：手机坐标对区界做点在多边形内判断（负责人定：不要求后端加字段）。边界还没查到时为 nil。
    static func district(containing coordinate: CLLocationCoordinate2D?, in boundaries: [XinghuoBoundary]) -> XinghuoBoundary? {
        guard let coordinate else { return nil }
        return boundaries.first { $0.contains(coordinate) }
    }

    /// 省级行政区的简称，按编码前两位。地图上和排行里都用简称（设计稿 v3 `short()`）。
    static let provinceNames: [String: String] = [
        "11": "北京", "12": "天津", "13": "河北", "14": "山西", "15": "内蒙古",
        "21": "辽宁", "22": "吉林", "23": "黑龙江",
        "31": "上海", "32": "江苏", "33": "浙江", "34": "安徽", "35": "福建", "36": "江西", "37": "山东",
        "41": "河南", "42": "湖北", "43": "湖南", "44": "广东", "45": "广西", "46": "海南",
        "50": "重庆", "51": "四川", "52": "贵州", "53": "云南", "54": "西藏",
        "61": "陕西", "62": "甘肃", "63": "青海", "64": "宁夏", "65": "新疆",
        "71": "台湾", "81": "香港", "82": "澳门",
    ]
}
