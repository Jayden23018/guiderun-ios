import AMapSearchKit
import Foundation
import os

/// 星火页「本市」「全国」要上色的区界和省界。
///
/// 🔒 **边界只能来自高德**（`AMapDistrictSearchRequest`，负责人 2026-11-30）。设计稿用的阿里云 DataV 边界数据不能进 App，
/// 也不换别的数据源。全国一档不铺底图、只画这里查到的省界（负责人 2026-11-30，backend#378）：
/// 高德给不给南海诸岛、台湾的边界，看真机日志里的 `extent` 行；缺什么由负责人拍板，不从别处补。
///
/// 查到后存本机（`Caches`），之后不再查：行政区划一年难得变一次。存档文件名带版本号，改了抽稀参数就换版本。
///
/// 配额（高德计费页，2026-11-30 查）：个人认证开发者行政区划查询 QPS 3、月 15 万次。首次进页面查约 45 次（本市约 10 + 全国 35，先本市后全国，见 `XinghuoViewModel.loadBoundaries`），
/// 之后读存档不再查。查询间隔 0.35 秒，低于 QPS 3。
@MainActor
protocol XinghuoBoundaryProviding: AnyObject {
    /// 一座城市下面各区县的边界。`cityAdcode` 是快照里的城市编码（直辖市是 `110000` 这种）。
    func districts(ofCity cityAdcode: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet
    /// 34 个省级行政区的边界。一个个查，每查到一个回调一次，地图上的省份逐个出现。
    func provinces(onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet
    /// 中国的轮廓（高德「中国」这一级的边界）。全国一档拿它做蒙版：轮廓以外盖上页面底色，只露出中国。查不到为 nil。
    func countryOutline() async throws -> XinghuoBoundary?
    /// 先查这些省（编码前两位）：有人的省先上色，没人的省不上色、晚到不影响画面。
    func prioritize(provinces: Set<String>)
}

extension XinghuoBoundaryProviding {
    func countryOutline() async throws -> XinghuoBoundary? { nil }
    func prioritize(provinces: Set<String>) {}
}

/// 一轮查询的结果。`isComplete == false`：有区 / 省没查到边界（单次失败可能是偶发的），结果照用，但不写存档，下次进页面补查。
struct XinghuoBoundarySet: Sendable, Equatable {
    let boundaries: [XinghuoBoundary]
    let isComplete: Bool
}

enum XinghuoBoundaryError: Error, Equatable {
    /// 没有高德 key（UI 测试构建、Mock）或用户还没同意隐私协议：边界不画，卡片照常。
    case searchUnavailable
    case notFound(String)
    case failed(String)
}

@MainActor
final class XinghuoBoundaryService: NSObject, XinghuoBoundaryProviding {
    static let shared = XinghuoBoundaryService()

    /// 抽稀容差（度）。本市一档屏幕上 1pt 约 150–250 米，0.0008°（约 90 米）看不出差别；
    /// 全国一档 1pt 约 15 公里，0.03°（约 3 公里）同样看不出。几万个点抽到几千个，`Canvas` 每帧画得动。
    static let cityTolerance = 0.0008
    static let nationTolerance = 0.03
    /// 两次查询之间至少隔这么久（秒）：高德行政区查询按 key 限 QPS，34 个省连着发会被拒。
    static let requestSpacing: TimeInterval = 0.35
    /// 存档版本。改了抽稀容差、解析规则就加一，旧存档自动作废。
    /// 2：负责人手机上已有 v1 存档，不会再查；加一让下次真机重查一遍，日志里才有南海诸岛、台湾那几行 `extent`（backend#378）。
    static let cacheVersion = 2

    private static let logger = Logger(subsystem: "com.culiu-tech.blindrun", category: "xinghuo-boundary")

    private var search: AMapSearchAPI?
    private var pending: CheckedContinuation<[DistrictInfo], Error>?
    /// 有一个查询占着高德（从等间隔到回调）。检查和置位之间没有挂起点，两个调用者不会同时拿到。
    private var isBusy = false
    private var memory: [String: [XinghuoBoundary]] = [:]
    private var inFlight: [String: Task<XinghuoBoundarySet, Error>] = [:]
    private var lastRequestAt = Date.distantPast
    private var preferredProvinces: Set<String> = []
    /// 中国轮廓的抽稀容差（度）。比省界细一倍：它是蒙版的边，放大后海岸线上看得出来。
    static let outlineTolerance = 0.015
    static let countryAdcode = "100000"

    /// 从高德结果里抄出来的部分。`AMapDistrict` 不是 `Sendable`，在代理回调里就地抄成值类型再回主线程。
    struct DistrictInfo: Sendable {
        let adcode: String
        let name: String
        let level: String
        let centerLat: Double
        let centerLng: Double
        let polylines: [String]
        let children: [DistrictInfo]
    }

    deinit {
        search?.delegate = nil
    }

    func districts(ofCity cityAdcode: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        try await cached("city-\(cityAdcode)", onProgress: onProgress) { [unowned self] progress in
            // 先查下级列表（不带边界）；直辖市下面先是「北京城区」这一级市，再往下一层才是区。
            guard let city = try await query(cityAdcode, subdistrict: 1, withBoundary: false).first else {
                return XinghuoBoundarySet(boundaries: [], isComplete: false)
            }
            var children = city.children
            if !children.isEmpty, children.allSatisfy({ $0.level == "city" }) {
                var flattened: [DistrictInfo] = []
                for child in children {
                    flattened += try await query(child.adcode, subdistrict: 1, withBoundary: false).first?.children ?? []
                }
                children = flattened
            }
            // 东莞、中山这类不设区的城市，下一级直接是街道（高德不给街道边界，街道的编码就是城市自己的）：整座城市当一块。
            let districts = children.filter { $0.level == "district" }
            return try await boundaries(of: districts.isEmpty ? [city] : districts, tolerance: Self.cityTolerance, progress: progress)
        }
    }

    func provinces(onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        try await cached("nation", onProgress: onProgress) { [unowned self] progress in
            let country = try await query(Self.countryAdcode, subdistrict: 1, withBoundary: false).first
            // 有人的省先查：它们要上色。原来按高德给的顺序一个个查 34 个省，要上色的省可能排在最后。
            let preferred = preferredProvinces
            let children = (country?.children ?? []).enumerated().sorted { lhs, rhs in
                let l = preferred.contains(XinghuoChoropleth.provinceCode(lhs.element.adcode))
                let r = preferred.contains(XinghuoChoropleth.provinceCode(rhs.element.adcode))
                return l != r ? l : lhs.offset < rhs.offset
            }.map(\.element)
            return try await boundaries(of: children, tolerance: Self.nationTolerance, progress: progress)
        }
    }

    func prioritize(provinces: Set<String>) { preferredProvinces = provinces }

    func countryOutline() async throws -> XinghuoBoundary? {
        try await cached("nation-outline", onProgress: { _ in }, fetch: { [unowned self] _ in
            guard let country = try await query(Self.countryAdcode, subdistrict: 0, withBoundary: true).first else {
                return XinghuoBoundarySet(boundaries: [], isComplete: false)
            }
            // 真机日志里这一行说明高德给了多少块、最南到哪（南海诸岛在不在，backend#378 待负责人拍板）。
            Self.logExtent(of: country)
            let rings = XinghuoBoundary.rings(fromAMap: country.polylines, tolerance: Self.outlineTolerance)
            guard !rings.isEmpty else { return XinghuoBoundarySet(boundaries: [], isComplete: false) }
            return XinghuoBoundarySet(boundaries: [XinghuoBoundary(adcode: Self.countryAdcode, name: country.name,
                                                                   centerLat: country.centerLat, centerLng: country.centerLng, rings: rings)],
                                      isComplete: true)
        }).boundaries.first
    }

    // MARK: - 存档

    /// 先看内存，再看本机存档，都没有才去查；同一个键同时只查一次（来回切范围不会发两遍）。
    private func cached(_ key: String, onProgress: @MainActor @escaping ([XinghuoBoundary]) -> Void,
                        fetch: @MainActor @escaping (@MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet)
        async throws -> XinghuoBoundarySet {
        if let hit = memory[key] { return XinghuoBoundarySet(boundaries: hit, isComplete: true) }
        if let stored = Self.load(key) {
            memory[key] = stored
            return XinghuoBoundarySet(boundaries: stored, isComplete: true)
        }
        if let running = inFlight[key] { return try await running.value }
        let task = Task { @MainActor in try await fetch(onProgress) }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let result = try await task.value
        guard result.isComplete else { return result }
        memory[key] = result.boundaries
        Self.save(result.boundaries, key: key)
        return result
    }

    private static func fileURL(_ key: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("xinghuo-boundary-v\(cacheVersion)-\(key).json")
    }

    private static func load(_ key: String) -> [XinghuoBoundary]? {
        guard let url = fileURL(key), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([XinghuoBoundary].self, from: data)
    }

    private static func save(_ boundaries: [XinghuoBoundary], key: String) {
        guard !boundaries.isEmpty, let url = fileURL(key), let data = try? JSONEncoder().encode(boundaries) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: - 查询

    /// 每个区 / 省单独查一次边界：高德带边界查询只返回被查的那一个的边界，不返回下级的。
    private func boundaries(of districts: [DistrictInfo], tolerance: Double,
                            progress: @MainActor @escaping ([XinghuoBoundary]) -> Void) async throws -> XinghuoBoundarySet {
        var result: [XinghuoBoundary] = []
        var complete = true
        let started = Date()
        var rawPoints = 0
        let prefix = tolerance == Self.nationTolerance ? "one-n-" : "one-c-"
        for district in districts {
            // 每个区 / 省单独存档：以前要整轮 34 个省全部成功才写存档，有一个失败下次进页面就整轮重查（全国每次都要等很久）。
            if let stored = Self.load(prefix + district.adcode)?.first {
                // 存的是空边界 = 高德明确没给这一块的边界，不再查。
                if !stored.rings.isEmpty {
                    result.append(stored)
                    progress(result)
                }
                continue
            }
            let found: DistrictInfo
            do {
                guard let first = try await query(district.adcode, subdistrict: 0, withBoundary: true).first else { continue }
                found = first
            } catch XinghuoBoundaryError.searchUnavailable {
                throw XinghuoBoundaryError.searchUnavailable
            } catch {
                // 个别区查不到边界（新设的区）或这一次失败（超了每秒次数、网络抖动）：这个区先不画，别的照查照画，
                // 这一轮不写存档、下次进页面整轮重查。以前任何一次失败都让整轮作废，镜头一直停在「区界没查完」（backend#378）。
                complete = false
                Self.logger.error("boundary \(district.adcode, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                continue
            }
            rawPoints += found.polylines.reduce(0) { $0 + $1.filter { $0 == ";" }.count + 1 }
            let rings = XinghuoBoundary.rings(fromAMap: found.polylines, tolerance: tolerance)
            let boundary = XinghuoBoundary(adcode: district.adcode, name: district.name,
                                           centerLat: district.centerLat, centerLng: district.centerLng, rings: rings)
            Self.save([boundary], key: prefix + district.adcode)
            guard !rings.isEmpty else {
                // 高德没给这一块的边界（iOS 文档写着边界「仅支持区县级别」）：这是高德的确定答复，不是偶发失败，
                // 不算「没查齐」—— 否则每次进页面都整轮重查。记下来，真机日志里看得到是哪个。
                Self.logger.error("boundary \(district.adcode, privacy: .public) \(district.name, privacy: .public): no polylines")
                continue
            }
            if tolerance == Self.nationTolerance { Self.logExtent(of: found) }
            result.append(boundary)
            progress(result)
        }
        let kept = result.reduce(0) { $0 + $1.rings.reduce(0) { $0 + $1.count / 2 } }
        // 真机补测时在「控制台」按 xinghuo-boundary 过滤，读这一行：查询次数、总耗时、抽稀前后点数。
        Self.logger.info("boundaries: \(districts.count, privacy: .public) queries, \(Date().timeIntervalSince(started), privacy: .public)s, points \(rawPoints, privacy: .public) -> \(kept, privacy: .public)")
        return XinghuoBoundarySet(boundaries: result, isComplete: complete)
    }

    /// 真机日志：一块边界有几段、最南最北到哪。海南给没给南海诸岛（最南约北纬 3.8°）、台湾有没有边界，都看这一行（backend#378）。
    private static func logExtent(of district: DistrictInfo) {
        var minLat = Double.infinity, maxLat = -Double.infinity
        for line in district.polylines {
            for pair in line.split(whereSeparator: { $0 == ";" || $0 == "|" }) {
                guard let lat = pair.split(separator: ",").last.flatMap({ Double($0) }) else { continue }
                minLat = min(minLat, lat)
                maxLat = max(maxLat, lat)
            }
        }
        let segments = district.polylines.reduce(0) { $0 + $1.split(separator: "|").count }
        logger.info("extent \(district.adcode, privacy: .public) \(district.name, privacy: .public): \(segments, privacy: .public) segments, lat \(minLat, privacy: .public)...\(maxLat, privacy: .public)")
    }

    private func query(_ keywords: String, subdistrict: Int, withBoundary: Bool) async throws -> [DistrictInfo] {
        if !AMapManager.isConfigured { AMapManager.configure() }
        guard AMapManager.isConfigured, AMapManager.isPrivacyAgreed else { throw XinghuoBoundaryError.searchUnavailable }
        if search == nil {
            search = AMapSearchAPI()
            search?.delegate = self
        }
        guard let search else { throw XinghuoBoundaryError.searchUnavailable }
        // 一次只发一个（见下）：本市和全国同时在查时，后来的等前一个回来。
        // `isBusy` 在退出等待后立刻置位（中间没有 await），所以不会有两个调用者同时过了这道门、后一个把前一个的续体盖掉。
        // ponytail: 轮询等待，够用；查询多起来再换成排队的 actor。
        while isBusy { try await Task.sleep(nanoseconds: 50_000_000) }
        isBusy = true
        defer { isBusy = false }
        let wait = Self.requestSpacing - Date().timeIntervalSince(lastRequestAt)
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        lastRequestAt = Date()

        let request = AMapDistrictSearchRequest()
        request.keywords = keywords
        request.subdistrict = subdistrict
        request.requireExtension = withBoundary
        // 一次只发一个：代理回调不带我们自己的标识，同时只有一个在等就不会对错号。
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            search.aMapDistrictSearch(request)
        }
    }

    private func finish(_ result: Result<[DistrictInfo], Error>) {
        pending?.resume(with: result)
        pending = nil
    }

    nonisolated private static func info(_ district: AMapDistrict) -> DistrictInfo {
        DistrictInfo(
            adcode: district.adcode ?? "",
            name: district.name ?? "",
            level: district.level ?? "",
            centerLat: Double(district.center?.latitude ?? 0),
            centerLng: Double(district.center?.longitude ?? 0),
            polylines: district.polylines ?? [],
            children: (district.districts ?? []).map(info)
        )
    }
}

extension XinghuoBoundaryService: AMapSearchDelegate {
    nonisolated func onDistrictSearchDone(_ request: AMapDistrictSearchRequest!, response: AMapDistrictSearchResponse!) {
        let districts = (response?.districts ?? []).map(Self.info)
        let keywords = request?.keywords ?? ""
        Task { @MainActor in
            self.finish(districts.isEmpty ? .failure(XinghuoBoundaryError.notFound(keywords)) : .success(districts))
        }
    }

    nonisolated func aMapSearchRequest(_ request: Any!, didFailWithError error: Error!) {
        let message = (error as NSError?)?.localizedDescription ?? ""
        Task { @MainActor in
            self.finish(.failure(XinghuoBoundaryError.failed(message)))
        }
    }
}
