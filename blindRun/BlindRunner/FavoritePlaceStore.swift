import Combine
import Foundation

/// 盲人端「常用出发地点」的本地存储。
///
/// **为什么值得存**：说地名是这条流程里最容易出错的一步，而且错得没有征兆。真机上出过
/// 在深圳南山说「阳光棕榈园」被定位到广东其它城市、说「前海万象」被定位到**海南**
/// （`openspec/changes/archive/2026-11-05-disambiguate-same-name-start-place`）。根因在「地名 → 坐标」那一段：
/// 同名 POI 满地都是，而看不见屏幕的人只能靠读回那一句话去判断对不对。
///
/// 收藏保存的是**已经解析好的坐标**，不是地名。再次使用时走 `selectPlace(_:)` 直接落到
/// `selectedStartPlace`，「地名 → 坐标」这一段整段不发生 —— 于是那类错误在常去的地点上
/// 概率归零，而常去的地点恰恰占了绝大多数次下单。
///
/// **纯本地，不与后端同步。** 后端没有这个能力，等它就等于这一版不做；而这份数据换设备丢了
/// 的代价只是重搜一次。要做云端同步是另一件事（要契约、要冲突合并、要账号迁移）。
@MainActor
final class FavoritePlaceStore: ObservableObject {

    /// 对标滴滴关怀版的常用地址条数。上限存在的理由不是存储成本，是**朗读成本** ——
    /// 读屏用户要从头听到尾才能选中最后一条，20 条的列表等于没有列表。
    static let capacity = 10

    /// 仅用于把历史存量搬走后删掉。**新数据不再写这里。**
    private static let legacyDefaultsKey = "aidrun.favorite-start-places.v1"

    private static let fileName = "favorite-start-places.v1.json"
    /// 默认出发地点的 id。id 里含坐标，所以和收藏放在同一个受保护目录，不进 `UserDefaults`。
    private static let defaultPlaceFileName = "default-start-place.v1.txt"

    @Published private(set) var places: [ResolvedPlace] = []
    @Published private(set) var defaultPlaceID: String?
    /// `setDefaultPlace` 每成功一次加一。约跑页靠它知道「刚明确选了一次」：选的还是原来的默认时 id 不变（#1046）。
    @Published private(set) var defaultPickCount = 0

    /// 默认出发地点。nil 表示用当前定位；收藏被删后也回到当前定位。
    var defaultPlace: ResolvedPlace? {
        places.first { $0.id == defaultPlaceID }
    }

    private let directory: URL

    /// - Parameter directory: 单测传一个临时目录，别污染真机上用户自己的收藏。
    init(directory: URL = FavoritePlaceStore.defaultDirectory) {
        self.directory = directory
        places = Self.load(from: directory)
        defaultPlaceID = Self.loadDefaultPlaceID(from: directory)
    }

    /// 重新读盘。首页和预约页各有一个实例，从预约页回来时要看到新收藏的地点。
    func reload() {
        places = Self.load(from: directory)
        defaultPlaceID = Self.loadDefaultPlaceID(from: directory)
    }

    /// 设置默认出发地点。传 nil 表示改回当前定位。
    /// - Returns: 真的存下了吗。没存下时不改内存里的值，免得当次显示已改、下次启动又变回去。
    @discardableResult
    func setDefaultPlace(_ place: ResolvedPlace?) -> Bool {
        let url = directory.appendingPathComponent(Self.defaultPlaceFileName)
        do {
            if let id = place?.id {
                try Data(id.utf8).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            } else if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            return false
        }
        defaultPlaceID = place?.id
        defaultPickCount += 1
        return true
    }

    /// 收藏比之前多了时，把最新的那条设为默认。新收藏排在最前。
    func adoptNewestPlace(ifCountExceeds count: Int) {
        guard places.count > count else { return }
        setDefaultPlace(places.first)
    }

    private static func loadDefaultPlaceID(from directory: URL) -> String? {
        let url = directory.appendingPathComponent(defaultPlaceFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 这个地点是不是已经收藏过了。判据是坐标不是名字 —— 同一个点用不同关键词搜出来，
    /// 高德给的 `title` 可能不同（「朝阳公园南门」/「朝阳公园(南门)」），
    /// 按名字判会让同一个点被收藏两遍，而两条读起来几乎一样的记录对读屏用户是纯噪音。
    func contains(_ place: ResolvedPlace) -> Bool {
        places.contains { $0.id == Self.identifier(for: place) }
    }

    /// 收藏一个地点。已存在则不重复添加，超出上限时挤掉最旧的一条。
    ///
    /// - Returns: 真的写进去了吗。`false` 表示「已经收藏过」或「这个地点不允许收藏」。
    @discardableResult
    func add(_ place: ResolvedPlace) -> Bool {
        // 演示坐标绝不落盘。它是一个北京的固定点，收藏之后看起来和真实收藏一模一样，
        // 而下一次用它下单就是把志愿者派到一个用户从没去过的地方（AGENTS.md §6 同一条口径：
        // demo 坐标不得当作真实位置使用）。
        guard place.source != .demoDefault else { return false }
        // 没有名字的地点收藏了也认不出来 —— 列表里一排「当前位置」等于没收藏。
        guard !place.title.trimmed.isEmpty else { return false }
        guard !contains(place) else { return false }

        var updated = places
        updated.insert(Self.normalized(place), at: 0)
        if updated.count > Self.capacity {
            updated.removeLast(updated.count - Self.capacity)
        }
        places = updated
        persist()
        return true
    }

    /// 已收藏的那一条（id 是按坐标算的，和传进来的 `place.id` 不同）。设默认时要用它，不能用传进来的原值。
    func storedPlace(matching place: ResolvedPlace) -> ResolvedPlace? {
        places.first { $0.id == Self.identifier(for: place) }
    }

    /// 删掉一条收藏。删的是默认出发地点时，默认一并改回当前定位（#817）——
    /// 不清的话落盘的默认 id 指向一条已经不存在的收藏，界面虽然退回当前定位，文件里却留着死值。
    ///
    /// - Returns: 删掉的是不是默认出发地点。列表页据此决定朗读「已改回当前定位」。
    @discardableResult
    func remove(id: String) -> Bool {
        guard places.contains(where: { $0.id == id }) else { return false }
        let wasDefault = defaultPlaceID == id
        places.removeAll { $0.id == id }
        persist()
        if wasDefault { setDefaultPlace(nil) }
        return wasDefault
    }

    // MARK: - Persistence

    /// 收藏记录的稳定标识：坐标本身。
    ///
    /// **不能沿用 `ResolvedPlace.id`** —— 语音解析出来的地点 id 恒为 `"voice-resolved"`
    /// （`BlindBookingViewModel.applyVoiceResolvedStartPlace`），收藏两个就撞成同一个 id，
    /// `ForEach` 会只渲染一条、删除会删错行。
    ///
    /// 保留 5 位小数（约 1.1 米）：同一个 POI 两次搜索返回的坐标可能有末位抖动，
    /// 不截断会让同一个地点被收藏两遍。
    private static func identifier(for place: ResolvedPlace) -> String {
        String(format: "favorite-%.5f,%.5f", place.latitude, place.longitude)
    }

    private static func normalized(_ place: ResolvedPlace) -> ResolvedPlace {
        ResolvedPlace(
            id: identifier(for: place),
            title: place.title.trimmed,
            addressText: place.addressText.trimmed,
            latitude: place.latitude,
            longitude: place.longitude,
            source: place.source
        )
    }

    // MARK: - 落盘位置

    /// **不是 `UserDefaults`。**
    ///
    /// 存的是 `title` + `addressText` + 5 位小数的经纬度（约 1 米）。一个视障用户的常去地点集合
    /// 直接就是「这个人什么时候会在哪」，泄露价值不比身份证号低 —— 而同一个仓库里，身份证号
    /// 只在内存中短暂存在、不写入 `UserDefaults`、Keychain 或任何日志，证书文件写着「不落 UserDefaults/Keychain」
    /// （`VolunteerCertificateUploadView.swift:22`）。`UserDefaults` 是 App 容器里的明文 plist，
    /// 没有 data protection class，且**进 iTunes / iCloud 备份**。
    ///
    /// 改落 Application Support 下的文件，两条属性缺一不可：
    /// - `.completeUnlessOpen`：静止时加密。不用 `.complete` 是因为它在锁屏后连已打开的句柄都读不了；
    ///   这份数据只在前台被读写，`UnlessOpen` 足够且不会制造锁屏期的静默失败。
    /// - `isExcludedFromBackup`：不进备份。这是 `UserDefaults` 拿不到的那一半。
    static let defaultDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("AidRun", isDirectory: true)
    }()

    private var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    #if DEBUG
    /// UI 用例把收藏放进临时目录，不碰手机上真实的常用地点。
    static func forHome() -> FavoritePlaceStore {
        guard ProcessInfo.processInfo.environment["AIDRUN_UI_TEST_SEED_HOME_FAVORITE"] == "1" else {
            return FavoritePlaceStore()
        }
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ui-test-home-favorites")
        try? FileManager.default.removeItem(at: directory)
        let store = FavoritePlaceStore(directory: directory)
        store.add(ResolvedPlace(
            id: "sample", title: "家附近操场", addressText: "家附近操场",
            latitude: 39.9400, longitude: 116.4700, source: .manual
        ))
        return store
    }
    #else
    static func forHome() -> FavoritePlaceStore { FavoritePlaceStore() }
    #endif

    /// 会话结束时清空。由 `AppState.performLocalSessionCleanup` 调用。
    ///
    /// 做成 static 而不是实例方法：这个 store 由页面各自持有（当初是旧下单页 `BlindBookingView` 的 `@StateObject`，
    /// 该页 #810 已删），`AppState` 手里没有它的引用，而登出时那个页面早已销毁。
    /// 顺带把历史存量那把明文 key 也删掉 —— 只搬家不删除等于把明文副本永远留在设备上。
    static func clearPersistedPlaces(
        directory: URL = FavoritePlaceStore.defaultDirectory,
        defaults: UserDefaults = .standard
    ) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(defaultPlaceFileName))
        defaults.removeObject(forKey: legacyDefaultsKey)
        // 首页的锻炼数据缓存同样不能留给下一个账号。
        defaults.removeObject(forKey: AppConstants.UserDefaultsKeys.blindHomeRunSnapshot)
    }

    private static func load(from directory: URL) -> [ResolvedPlace] {
        let url = directory.appendingPathComponent(fileName)
        // 存量迁移：老版本写在 `UserDefaults` 里。搬过来之后要删掉那把 key ——
        // 留着就等于这次改动只是多了一份副本，明文那份照旧躺在备份里。
        //
        // **顺序：先写成功，再删旧的。** 反过来（先删后写）有一个真实的数据丢失窗口：
        // `write` 里每一步都是 `try?`，磁盘满 / 目录建不出来时它安静地什么也没写，
        // 而旧的那份已经被删了 —— 当次会话还看得见收藏（`migrated` 已经在内存里），
        // 下次冷启动两边都读不到，用户的收藏无声消失。
        if !FileManager.default.fileExists(atPath: url.path),
           let legacy = UserDefaults.standard.data(forKey: legacyDefaultsKey) {
            let migrated = (try? JSONDecoder().decode([ResolvedPlace].self, from: legacy)) ?? []
            // 空集合（解不出来，或本来就是空的）没有东西可丢，直接删；
            // 有内容的必须等 `write` 确认落盘。写失败就把旧 key 留着，下次启动再试一次。
            if migrated.isEmpty || write(migrated, to: directory) {
                UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
            }
            return migrated
        }
        guard let data = try? Data(contentsOf: url) else { return [] }
        // 解不出就当没有收藏，**但不删那份文件** —— 下一次 `persist()` 才会覆盖它。
        // 这是本地便利数据，读失败的代价是用户少了几条快捷方式，不值得为它加一条错误提示；
        // 但也没有理由主动把用户的东西删掉。
        return (try? JSONDecoder().decode([ResolvedPlace].self, from: data)) ?? []
    }

    /// - Returns: 真的落盘了吗。迁移路径靠这个返回值决定要不要删掉旧的明文那份 ——
    ///   全 `try?` 吞掉错误、再让调用方假设写成功，正是数据丢失的那条路。
    @discardableResult
    private static func write(_ places: [ResolvedPlace], to directory: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(places) else { return false }
        // `applicationSupportDirectory` 在 iOS 上**不保证已存在**（不像 Documents），
        // 首次写入必须自己建；建不出来后面的写必然失败，所以这里的失败要往外传。
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(
                to: directory.appendingPathComponent(fileName),
                options: [.atomic, .completeFileProtectionUnlessOpen]
            )
        } catch {
            return false
        }
        // 「不进备份」标在目录上。它失败不影响数据可用性（只是没被排除出备份），
        // 所以不当作写失败 —— 否则一个备份属性设不上就会让上面那份数据被判成没写成。
        var dir = directory
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? dir.setResourceValues(resourceValues)
        return true
    }

    private func persist() {
        Self.write(places, to: directory)
    }
}
