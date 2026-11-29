import Combine
import CoreLocation
import Foundation

/// 星火页的状态：一份快照、当前范围、点中的那根柱子。请求与状态判定都在这里，视图只画。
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
    /// 本市 / 全国范围里点中的区或城市。切范围、点空白处时清掉。
    @Published private(set) var selected: XinghuoSnapshot.Region?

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
            if let selected, !regions(in: scope).contains(selected) { self.selected = nil }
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

    /// `nil` = 点在空白处，回到全市 / 全国。附近范围没有柱子可点。
    func select(region: XinghuoSnapshot.Region?) {
        guard scope != .nearby else { return }
        selected = region
    }

    func regions(in scope: XinghuoScope) -> [XinghuoSnapshot.Region] {
        switch scope {
        case .nearby: return []
        case .city: return snapshot?.city?.districts ?? []
        case .nation: return snapshot?.nation.cities ?? []
        }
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
            return XinghuoCopy.cityCard(snapshot, selected: selected, hasLocation: origin != nil)
        case .nation:
            return XinghuoCopy.nationCard(snapshot, selected: selected)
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
            return XinghuoCopy.citySummary(snapshot, hasLocation: origin != nil)
        case .nation:
            return XinghuoCopy.nationSummary(snapshot)
        }
    }

    private static func isOffline(_ error: Error) -> Bool {
        guard case .networkError(let underlying)? = error as? APIError else { return false }
        let code = URLError.Code(rawValue: (underlying as NSError).code)
        return [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(code)
    }
}
