import Combine
import CoreLocation
import Foundation

/// 星火页的状态：一份快照、当前范围、看陪跑员还是跑者、点中的区或省、区界和省界。请求与状态判定都在这里，视图只画。
@MainActor
final class XinghuoViewModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        /// `origin` = 这次请求带的坐标；`nil` 表示没带（没开定位或还没拿到真实位置）。
        case loaded(XinghuoSnapshot, origin: CLLocationCoordinate2D?)
        /// 接口失败（含后端还没上线时的 404）。**正式版不拿任何假数据顶替。**
        case failed
        case offline

        static func == (lhs: Phase, rhs: Phase) -> Bool {
            switch (lhs, rhs) {
            case (.loading, .loading), (.failed, .failed), (.offline, .offline):
                return true
            case let (.loaded(a, originA), .loaded(b, originB)):
                return a == b && originA?.latitude == originB?.latitude && originA?.longitude == originB?.longitude
            default:
                return false
            }
        }
    }

    /// 盖在地图上的那块提示：标题、说明、按钮。
    struct Overlay: Equatable {
        enum Action: Equatable {
            case reload
            case openSettings
        }

        let title: String
        let detail: String
        let action: Action?
    }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var scope: XinghuoScope = .nearby
    /// 地图和排行看哪一种人（右上角两个胶囊）。三个范围共用，切范围不重置。
    @Published private(set) var metric: XinghuoMetric = .volunteers
    /// 本市范围点中的区、全国范围点中的省（省是编码前两位）。切范围、点空白处时清掉。
    @Published private(set) var selected: String?
    /// 本市各区、全国各省的边界（高德，`XinghuoBoundaryService`）。查到一个多一个，地图逐个上色。
    @Published private(set) var cityBoundaries: [XinghuoBoundary] = []
    @Published private(set) var provinceBoundaries: [XinghuoBoundary] = []
    /// 中国的轮廓。全国一档铺高德底图，轮廓以外盖上页面底色（负责人 2026-11-30：全国也要真实地图，只显示中国）。
    /// 没查到时全国不铺底图：不能把别国露出来。
    @Published private(set) var countryOutline: XinghuoBoundary?
    /// 区界查齐了（每个区都有）。卡片「9 个区里」的总数只在查齐时说。
    @Published private(set) var cityBoundariesComplete = false
    /// 这座城市的范围（查完一轮后区界的外接框，缺个别区也算）。本市的初始镜头和拖动边界按它算；没查完时为 nil。
    /// **不拿接口的区列表顶替**：契约里它只列有人的区，按它取景会把镜头收紧到那几个区，别的区全在画外（backend#378 真机问题 2）。
    @Published private(set) var cityExtent: XinghuoBounds?
    /// 省界查齐了。半截失败（查到一半断网）时为 false，下次进页面重查。
    private var provincesComplete = false
    /// 已查齐或正在查的城市。快照换了城市（人走到别的城市）要重查；没查齐时清掉，下次补查。
    private var cityBoundaryCode: String?
    /// `cityBoundaries` 属于哪座城市。补查同一座城市时不先清空，地图不闪。
    private var cityBoundaryOwner: String?
    /// 正在跑的那一轮。一次只跑一轮、先本市后全国：以前本市和全国两轮同时排队等高德，
    /// 先抢到的那一轮一口气查完别人才轮得到，本市要等全国 35 次查完（backend#378）。
    private var boundaryLoad: Task<Void, Never>?

    private var loadedAt: Date?
    /// 每次请求加一。回来的响应不是最新那次就丢掉：进页面时先发了不带坐标的一次，定位到了又发一次，
    /// 先发的可能后到，不能让它把带坐标的结果盖掉。
    private var latestRequest = 0

    /// 回到这一页时，上一份快照超过这么久就重新拉（秒）。契约：数字最多约 5 分钟延迟、不要轮询，
    /// 按账号每小时限 60 次 —— 来回切标签页不该把额度用光。
    static let refreshInterval: TimeInterval = 300

    var snapshot: XinghuoSnapshot? {
        if case .loaded(let snapshot, _) = phase { return snapshot }
        return nil
    }

    var origin: CLLocationCoordinate2D? {
        if case .loaded(_, let origin) = phase { return origin }
        return nil
    }

    /// 要不要（再）拉一次：没拉过、上次失败、过期了，或者上次没带坐标而现在有了。
    func needsLoad(origin: CLLocationCoordinate2D?, now: Date = Date()) -> Bool {
        guard case .loaded(_, let loadedOrigin) = phase, let loadedAt else { return true }
        if loadedOrigin == nil, origin != nil { return true }
        return now.timeIntervalSince(loadedAt) >= Self.refreshInterval
    }

    func load(using service: any XinghuoServing, origin: CLLocationCoordinate2D?, now: Date = Date()) async {
        // 已有数据时刷新不把屏幕切回「加载中」：数字原地换，地图不闪。
        if snapshot == nil { phase = .loading }
        latestRequest += 1
        let request = latestRequest
        do {
            let snapshot = try await service.snapshot(latitude: origin?.latitude, longitude: origin?.longitude)
            guard request == latestRequest else { return }
            phase = .loaded(snapshot, origin: origin)
            loadedAt = now
            if let selected, !areaCodes(in: scope).contains(selected) { self.selected = nil }
        } catch {
            // 切走 tab 时 `.task` 被取消 —— 那不是加载失败，别把「加载失败」留在屏幕上。
            guard !Task.isCancelled, request == latestRequest else { return }
            // 已经有一份数据时，刷新失败就留着旧的：比整页换成「加载失败」有用。
            guard snapshot == nil else { return }
            phase = Self.isOffline(error) ? .offline : .failed
        }
    }

    func select(scope: XinghuoScope) {
        guard scope != self.scope else { return }
        self.scope = scope
        selected = nil
    }

    func select(metric: XinghuoMetric) {
        self.metric = metric
    }

    /// `nil` = 点在空白处，回到全市 / 全国。附近范围没有区可点。
    func select(adcode: String?) {
        guard scope != .nearby else { return }
        selected = adcode
    }

    /// 地图上能点中的编码：本市是区界的编码，全国是省份编码（两位）。
    private func areaCodes(in scope: XinghuoScope) -> [String] {
        switch scope {
        case .nearby: return []
        case .city: return cityBoundaries.map(\.adcode) + (snapshot?.city?.districts.map(\.adcode) ?? [])
        case .nation: return provinceBoundaries.map { XinghuoChoropleth.provinceCode($0.adcode) }
            + XinghuoChoropleth.provinces(snapshot?.nation.cities ?? []).map(\.adcode)
        }
    }

    // MARK: - 区界和省界

    /// 查本市区界（换了城市才重查）和全国省界（只查一次）。查不到（没有高德 key、没网）就不上色，卡片和排行照常。
    /// 同时被叫两次（进页面一次、快照到了一次）时，后来的等前一轮跑完再看还缺什么，不会两轮交错。
    func loadBoundaries(using provider: any XinghuoBoundaryProviding) async {
        while let running = boundaryLoad { await running.value }
        let task = Task { [weak self] in
            await self?.loadCityBoundaries(using: provider)
            await self?.loadProvinceBoundaries(using: provider)
            self?.boundaryLoad = nil
        }
        boundaryLoad = task
        await task.value
    }

    private func loadCityBoundaries(using provider: any XinghuoBoundaryProviding) async {
        guard let code = snapshot?.city?.adcode, code != cityBoundaryCode else { return }
        cityBoundaryCode = code
        if cityBoundaryOwner != code {
            cityBoundaryOwner = code
            cityBoundaries = []
            cityExtent = nil
            cityBoundariesComplete = false
        }
        do {
            let found = try await provider.districts(ofCity: code) { [weak self] partial in
                guard let self, self.cityBoundaryOwner == code else { return }
                self.cityBoundaries = Self.merged(self.cityBoundaries, partial)
            }
            guard cityBoundaryOwner == code else { return }
            cityBoundaries = Self.merged(cityBoundaries, found.boundaries)
            cityBoundariesComplete = found.isComplete
            // 下次进页面补查缺的区。
            if !found.isComplete { cityBoundaryCode = nil }
        } catch {
            // 整轮失败（没有高德 key、没网）：已经到的留着，下次进页面再试。
            if cityBoundaryCode == code { cityBoundaryCode = nil }
        }
        if cityBoundaryOwner == code { cityExtent = XinghuoBounds.enclosing(cityBoundaries) }
    }

    private func loadProvinceBoundaries(using provider: any XinghuoBoundaryProviding) async {
        guard let snapshot else { return }
        // 先查轮廓（一次查询）：底图和蒙版先出来，各省的颜色随后一个个到。
        if countryOutline == nil { countryOutline = try? await provider.countryOutline() }
        guard !provincesComplete else { return }
        provider.prioritize(provinces: Set(XinghuoChoropleth.provinces(snapshot.nation.cities).map(\.adcode)))
        // 失败时留着已经到的那几个省（比整张图空着有用），`provincesComplete` 不置位，下次进页面重查。
        let found = try? await provider.provinces { [weak self] partial in
            guard let self else { return }
            self.provinceBoundaries = Self.merged(self.provinceBoundaries, partial)
        }
        if let found {
            provinceBoundaries = Self.merged(provinceBoundaries, found.boundaries)
            provincesComplete = found.isComplete
        }
    }

    /// 补查同一座城市（或全国）时，新到的按编码顶替旧的，没再查到的留着：补查时已经画出来的区不先消失再一个个长回来，
    /// 补查整轮失败时也不清空。
    static func merged(_ existing: [XinghuoBoundary], _ arrived: [XinghuoBoundary]) -> [XinghuoBoundary] {
        let fresh = Dictionary(arrived.map { ($0.adcode, $0) }, uniquingKeysWith: { _, last in last })
        let kept = existing.map { fresh[$0.adcode] ?? $0 }
        let known = Set(existing.map(\.adcode))
        return kept + arrived.filter { !known.contains($0.adcode) }
    }

    /// 你所在的区：请求坐标落在哪个区界里。没定位、区界还没查到时为 nil。
    var mineDistrict: XinghuoPlace? {
        XinghuoChoropleth.district(containing: origin, in: cityBoundaries).map { XinghuoPlace(adcode: $0.adcode, name: $0.name) }
    }

    /// 你所在的区里你站的那一块的范围，本市取景用。区界还没查完时为 nil：查到一半时你所在的区可能还没到。
    var mineDistrictBounds: XinghuoBounds? {
        guard cityExtent != nil else { return nil }
        return XinghuoChoropleth.district(containing: origin, in: cityBoundaries)?.blockBounds(containing: origin)
    }

    /// 各区（6 位编码）/ 各省（编码前两位）在第几档，0…4。地图上色用；不在里面的是 0 档。
    func tiers(_ scope: XinghuoScope) -> [String: Int] {
        guard let snapshot else { return [:] }
        let totals: [XinghuoAreaTotal]
        switch scope {
        case .nearby: return [:]
        case .city:
            guard let city = snapshot.city else { return [:] }
            totals = Array(XinghuoScene.cityTotals(cityBoundaries, city: city).values)
        case .nation: totals = XinghuoChoropleth.provinces(snapshot.nation.cities)
        }
        let maximum = totals.map { $0.count(metric) }.max() ?? 0
        return Dictionary(totals.map { ($0.adcode, XinghuoChoropleth.tier($0.count(metric), max: maximum)) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - 文案

    /// 提示块。加载中 / 失败 / 没网三个范围都挡；没定位只挡附近（本市由卡片说明要定位，全国照常）。
    /// `canOpenSettings` = 用户拒绝过定位，按钮才有地方可去。
    func overlay(canOpenSettings: Bool) -> Overlay? {
        switch phase {
        case .loading:
            return Overlay(title: XinghuoCopy.loadingTitle, detail: XinghuoCopy.loadingDetail, action: nil)
        case .failed:
            return Overlay(title: XinghuoCopy.failedTitle, detail: XinghuoCopy.failedDetail, action: .reload)
        case .offline:
            return Overlay(title: XinghuoCopy.offlineTitle, detail: XinghuoCopy.offlineDetail, action: .reload)
        case .loaded(let snapshot, _):
            guard scope == .nearby, snapshot.nearby == nil else { return nil }
            return Overlay(
                title: XinghuoCopy.noLocationTitle,
                detail: XinghuoCopy.noLocationDetail,
                action: canOpenSettings ? .openSettings : nil
            )
        }
    }

    func card(role: UserRole) -> XinghuoCard? {
        guard case .loaded(let snapshot, let origin) = phase else { return nil }
        switch scope {
        case .nearby:
            guard let nearby = snapshot.nearby, let origin else { return nil }
            return XinghuoCopy.nearbyCard(snapshot, nearby: nearby, role: role, origin: origin)
        case .city:
            return XinghuoCopy.cityCard(snapshot, metric: metric, mine: mineDistrict, selected: selected,
                                        districtCount: cityBoundariesComplete ? cityBoundaries.count : nil, hasLocation: origin != nil)
        case .nation:
            return XinghuoCopy.nationCard(snapshot, metric: metric, selected: selected)
        }
    }

    /// 页面第一个读屏元素念的话。提示块出现时念提示块。
    func summary(role: UserRole, canOpenSettings: Bool) -> String {
        if let overlay = overlay(canOpenSettings: canOpenSettings) {
            return XinghuoCopy.overlaySummary(title: overlay.title, detail: overlay.detail)
        }
        guard case .loaded(let snapshot, let origin) = phase else { return "" }
        switch scope {
        case .nearby:
            guard let nearby = snapshot.nearby, let origin else { return "" }
            return XinghuoCopy.nearbySummary(snapshot, nearby: nearby, role: role, origin: origin)
        case .city:
            return XinghuoCopy.citySummary(snapshot, metric: metric, mine: mineDistrict, hasLocation: origin != nil)
        case .nation:
            return XinghuoCopy.nationSummary(snapshot, metric: metric)
        }
    }

    private static func isOffline(_ error: Error) -> Bool {
        guard case .networkError(let underlying)? = error as? APIError else { return false }
        let code = URLError.Code(rawValue: (underlying as NSError).code)
        return [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(code)
    }
}
