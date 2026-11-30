import XCTest
@testable import blindRun

/// 常用出发地点接后端（#648）：云端为准、本机作离线缓存、首次迁移。
/// 规格见 `openspec/changes/sync-favorite-start-places-with-backend/specs/blind-favorite-place-sync/spec.md`。
@MainActor
final class FavoritePlaceSyncTests: XCTestCase {

    private var directory: URL!
    private let userID: Int64 = 42
    /// 现在登录的是谁。用例在请求途中把它改掉，模拟登出或换号。
    private let session = FakeSession()

    override func setUp() {
        super.setUp()
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("aidrun.tests.favorite-sync.\(UUID().uuidString)", isDirectory: true)
        session.currentUserID = userID
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        directory = nil
        super.tearDown()
    }

    // MARK: - 迁移

    /// 本机和云端同一个点（坐标相同、名字不同）只算一个，不再上传；只传云端没有的那一条。
    func testMigrationUploadsOnlyPlacesTheBackendDoesNotHave() async {
        let store = await localStore(with: [
            place("朝阳公园(南门)", 39.9342, 116.4740),
            place("五角场", 31.2989, 121.5069),
        ])
        let service = FakeFavoriteAddressService(remote: [remote(1, "朝阳公园南门", 39.9342, 116.4740)])
        connect(store, service)

        await store.refresh()

        XCTAssertEqual(service.createdLabels, ["五角场"], "同一个点被重复上传，或该传的没传")
        XCTAssertEqual(Set(store.places.map(\.title)), ["朝阳公园南门", "五角场"])
        XCTAssertEqual(store.places.count, 2, "同一个点在列表里出现了两遍")
        XCTAssertTrue(store.hasMigrated(userID: userID))
    }

    /// 传失败的留在本机，不记「迁移过了」；下次拉取再传一次。
    func testFailedUploadStaysLocalAndIsRetriedNextTime() async {
        let store = await localStore(with: [place("五角场", 31.2989, 121.5069)])
        let service = FakeFavoriteAddressService(remote: [])
        service.createFailures = 1
        connect(store, service)

        await store.refresh()

        XCTAssertEqual(store.places.map(\.title), ["五角场"], "没传上去的收藏被云端的空列表冲掉了")
        XCTAssertFalse(store.hasMigrated(userID: userID))

        await store.refresh()

        XCTAssertEqual(service.createdLabels, ["五角场"])
        XCTAssertTrue(store.hasMigrated(userID: userID))
        XCTAssertEqual(store.places.map(\.title), ["五角场"])
    }

    /// 迁移过之后以云端为准：别的设备删掉的（本机有云端 id、云端列表里没有）这边也消失。
    func testAfterMigrationTheBackendListReplacesTheCache() async {
        let service = FakeFavoriteAddressService(remote: [])
        let store = FavoritePlaceStore(directory: directory)
        connect(store, service)
        _ = await store.add(place("人民广场", 31.2304, 121.4737))
        await store.refresh() // 记下迁移标记
        XCTAssertTrue(store.hasMigrated(userID: userID))

        service.remote = [] // 别的设备删了
        await store.refresh()

        XCTAssertTrue(store.places.isEmpty)
    }

    /// 迁移标记按账号记：换一个账号要重新迁移。
    func testMigrationMarkIsPerAccount() async {
        let store = await localStore(with: [place("五角场", 31.2989, 121.5069)])
        connect(store, FakeFavoriteAddressService(remote: []))
        await store.refresh()

        XCTAssertTrue(store.hasMigrated(userID: userID))
        XCTAssertFalse(store.hasMigrated(userID: userID + 1))
    }

    // MARK: - 离线

    /// 拉不到云端列表时照常用本机缓存，什么也不改。
    func testOfflineRefreshKeepsTheCache() async {
        let store = await localStore(with: [place("五角场", 31.2989, 121.5069)])
        let service = FakeFavoriteAddressService(remote: [])
        service.listError = APIError.networkError(URLError(.notConnectedToInternet))
        connect(store, service)

        await store.refresh()

        XCTAssertEqual(store.places.map(\.title), ["五角场"])
        XCTAssertEqual(FavoritePlaceStore(directory: directory).places.map(\.title), ["五角场"], "离线时缓存被改了")
        XCTAssertFalse(store.hasMigrated(userID: userID))
    }

    // MARK: - 写

    /// 云端到顶：念「先删一个」，不念笼统的「保存失败」，列表不变。
    func testBackendLimitIsReportedAsFullAndAsksToDeleteOneFirst() async {
        let service = FakeFavoriteAddressService(remote: [])
        service.createError = APIError.serverError(ErrorResponse(
            code: "FAVORITE_ADDRESS_LIMIT_EXCEEDED",
            message: "最多只能收藏 20 个地址，请先删除不用的"
        ))
        let store = FavoritePlaceStore(directory: directory)
        connect(store, service)

        let addition = await store.add(place("五角场", 31.2989, 121.5069))

        XCTAssertEqual(addition, .full)
        XCTAssertTrue(store.places.isEmpty)
        XCTAssertTrue(BlindStartPlaceCopy.full.contains("先"), "到顶文案没有让人先删一个")
        XCTAssertTrue(BlindStartPlaceCopy.full.contains("删"))
        // 同一个码走通用错误映射时念的也是这一句（不是后端原文里的「20 个」）。
        let mapped = APIError.serverError(ErrorResponse(code: "FAVORITE_ADDRESS_LIMIT_EXCEEDED", message: "最多只能收藏 20 个地址"))
        XCTAssertEqual(mapped.localizedMessage, BlindStartPlaceCopy.full)
    }

    /// 本机满 10 个时不发请求，直接回 `.full`。
    func testLocalCapacitySendsNoRequest() async {
        let service = FakeFavoriteAddressService(remote: [])
        let store = FavoritePlaceStore(directory: directory)
        connect(store, service)
        for index in 0..<FavoritePlaceStore.capacity {
            _ = await store.add(place("地点\(index)", 39.9 + Double(index) / 1000, 116.4))
        }
        let sentBefore = service.createdLabels.count

        let addition = await store.add(place("多出来的", 40.5, 116.4))

        XCTAssertEqual(addition, .full)
        XCTAssertEqual(service.createdLabels.count, sentBefore)
    }

    /// 请求失败：不进列表，原因带回去给页面念。
    func testFailedAddLeavesTheListUnchanged() async {
        let service = FakeFavoriteAddressService(remote: [])
        service.createError = APIError.networkError(URLError(.notConnectedToInternet))
        let store = FavoritePlaceStore(directory: directory)
        connect(store, service)

        let addition = await store.add(place("五角场", 31.2989, 121.5069))

        guard case .failed(let reason) = addition else { return XCTFail("应该是 .failed，实际 \(addition)") }
        XCTAssertFalse(reason.isEmpty)
        XCTAssertTrue(store.places.isEmpty)
    }

    /// 删除：先删云端，成功后才删缓存；删失败时这一行留着。
    func testFailedDeleteKeepsThePlace() async {
        let service = FakeFavoriteAddressService(remote: [])
        let store = FavoritePlaceStore(directory: directory)
        connect(store, service)
        _ = await store.add(place("五角场", 31.2989, 121.5069))
        let saved = try! XCTUnwrap(store.places.first)
        service.deleteError = APIError.networkError(URLError(.timedOut))

        let removal = await store.remove(id: saved.id)

        guard case .failed = removal else { return XCTFail("应该是 .failed，实际 \(removal)") }
        XCTAssertEqual(store.places.map(\.title), ["五角场"])
    }

    /// 云端已经没有这一条（别的设备先删了）：照删成功处理。
    func testDeletingAPlaceTheBackendNoLongerHasCountsAsRemoved() async {
        let service = FakeFavoriteAddressService(remote: [])
        let store = FavoritePlaceStore(directory: directory)
        connect(store, service)
        _ = await store.add(place("五角场", 31.2989, 121.5069))
        let saved = try! XCTUnwrap(store.places.first)
        service.deleteError = APIError.serverError(ErrorResponse(code: "RESOURCE_NOT_FOUND", message: "常用地址不存在"))

        let removal = await store.remove(id: saved.id)

        XCTAssertEqual(removal, .removed(wasDefault: false))
        XCTAssertTrue(store.places.isEmpty)
    }

    // MARK: - 请求体与响应

    /// 四个字段每次都带（后端 PUT 是全量覆盖，同一个请求体）；没地址时拿名字补必填的 `address`；名字按 UTF-16 截到 20。
    func testRequestBodyCarriesAllFourFields() throws {
        let request = FavoriteAddressRequest(place: ResolvedPlace(
            id: "x", title: "一二三四五六七八九十一二三四五六七八九十多出来", addressText: "  ",
            latitude: 31.2989, longitude: 121.5069, source: .manual
        ))

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])

        XCTAssertEqual(Set(json.keys), ["label", "address", "latitude", "longitude"])
        XCTAssertEqual(request.label.utf16.count, 20)
        XCTAssertEqual(request.address, "一二三四五六七八九十一二三四五六七八九十多出来")
        XCTAssertEqual(json["latitude"] as? Double, 31.2989)
        XCTAssertEqual(json["longitude"] as? Double, 121.5069)
    }

    /// 缺名字或缺坐标的云端条目跳过；地址和名字一样的当没有地址。
    func testBackendEntriesWithoutCoordinatesAreSkipped() {
        let entries = FavoritePlaceStore.cachedEntries(from: [
            FavoriteAddressResponse(id: 1, label: "家", address: "家", latitude: 31.1, longitude: 121.1),
            FavoriteAddressResponse(id: 2, label: "查不到坐标的地方", address: "某路 1 号", latitude: nil, longitude: nil),
            FavoriteAddressResponse(id: 3, label: nil, address: "某路 2 号", latitude: 31.2, longitude: 121.2),
        ])

        XCTAssertEqual(entries.map(\.serverID), [1])
        XCTAssertEqual(entries.first?.place.addressText, "")
    }

    /// 列表响应里多出的 `createdAt`、坐标为 null 都不能让整份列表解码失败。
    func testResponseDecodesWithNullCoordinatesAndExtraKeys() throws {
        let json = Data("""
        [{"id":7,"label":"家","address":"某路","latitude":null,"longitude":null,"createdAt":"2026-11-30T10:00:00.123"}]
        """.utf8)

        let decoded = try JSONDecoder().decode([FavoriteAddressResponse].self, from: json)

        XCTAssertEqual(decoded.first?.id, 7)
        XCTAssertNil(decoded.first?.latitude)
    }

    // MARK: - 换账号（安全审查 Important 1、2）

    /// 收藏请求在路上时登出：登出已清盘，请求回来不许把这个人的地点写回去（否则下一个账号登录会读到、再传走）。
    func testLoggingOutWhileAnAddIsInFlightWritesNothingBack() async {
        let store = FavoritePlaceStore(directory: directory)
        let service = FakeFavoriteAddressService(remote: [])
        connect(store, service)
        let session = self.session, directory: URL = self.directory
        service.onCreate = {
            session.currentUserID = nil
            try? FileManager.default.removeItem(at: directory) // 登出清盘
        }

        let addition = await store.add(place("五角场", 31.2989, 121.5069))

        XCTAssertEqual(addition, .abandoned)
        XCTAssertTrue(FavoritePlaceStore(directory: directory).places.isEmpty, "登出后上一个账号的地点又被写回了盘")
    }

    /// 迁移上传途中登出：剩下的不再发（发出去就是带着下一个账号的 token），已清的盘也不写回。
    func testLoggingOutDuringMigrationStopsUploadingAndWritesNothingBack() async {
        let store = await localStore(with: [
            place("五角场", 31.2989, 121.5069),
            place("人民广场", 31.2304, 121.4737),
        ])
        let service = FakeFavoriteAddressService(remote: [])
        connect(store, service)
        let session = self.session, directory: URL = self.directory
        service.onCreate = {
            session.currentUserID = nil
            try? FileManager.default.removeItem(at: directory)
        }

        await store.refresh()

        XCTAssertEqual(service.createdLabels.count, 1, "登出之后还在往云端传")
        XCTAssertTrue(FavoritePlaceStore(directory: directory).places.isEmpty, "登出后上一个账号的地点又被写回了盘")
        XCTAssertFalse(store.hasMigrated(userID: userID))
    }

    /// 盘上留着别的账号的缓存（清盘没赶上）：接上新账号时先整份丢掉，一条也不传进新账号。
    func testCacheOfAnotherAccountIsDiscardedInsteadOfUploaded() async {
        let first = await localStore(with: [place("五角场", 31.2989, 121.5069)])
        connect(first, FakeFavoriteAddressService(remote: []))
        let otherUser = userID + 1
        session.currentUserID = otherUser
        let store = FavoritePlaceStore(directory: directory)
        let service = FakeFavoriteAddressService(remote: [])

        store.connect(service: service, userID: otherUser) { [session] in session.currentUserID }
        await store.refresh()

        XCTAssertTrue(service.createdLabels.isEmpty, "上一个账号的地点被传进了新账号")
        XCTAssertTrue(store.places.isEmpty)
    }

    // MARK: - Helpers

    private func connect(_ store: FavoritePlaceStore, _ service: any FavoriteAddressServing) {
        store.connect(service: service, userID: userID) { [session] in session.currentUserID }
    }

    /// 升级前就存在本机的老收藏：没接后端时写进去。
    private func localStore(with places: [ResolvedPlace]) async -> FavoritePlaceStore {
        let store = FavoritePlaceStore(directory: directory)
        for item in places.reversed() { _ = await store.add(item) }
        return store
    }

    private func place(_ title: String, _ latitude: Double, _ longitude: Double) -> ResolvedPlace {
        ResolvedPlace(id: "poi", title: title, addressText: "\(title)地址", latitude: latitude, longitude: longitude, source: .manual)
    }

    private func remote(_ id: Int64, _ label: String, _ latitude: Double, _ longitude: Double) -> FavoriteAddressResponse {
        FavoriteAddressResponse(id: id, label: label, address: "\(label)地址", latitude: latitude, longitude: longitude)
    }
}

/// 云端那一份的桩：内存里一张表，可以按次数注入失败。
final class FakeFavoriteAddressService: FavoriteAddressServing, @unchecked Sendable {
    var remote: [FavoriteAddressResponse]
    var listError: Error?
    var createError: Error?
    /// 前几次 POST 失败，之后成功。
    var createFailures = 0
    var deleteError: Error?
    /// 每次 POST 进来时先调，用例拿它模拟「请求在路上时登出」。
    var onCreate: (@Sendable () -> Void)?
    private(set) var createdLabels: [String] = []
    private var nextID: Int64 = 100

    init(remote: [FavoriteAddressResponse]) {
        self.remote = remote
    }

    func favoriteAddresses() async throws -> [FavoriteAddressResponse] {
        if let listError { throw listError }
        return remote
    }

    func createFavoriteAddress(_ request: FavoriteAddressRequest) async throws -> FavoriteAddressResponse {
        onCreate?()
        if let createError { throw createError }
        if createFailures > 0 {
            createFailures -= 1
            throw APIError.networkError(URLError(.timedOut))
        }
        createdLabels.append(request.label)
        let created = FavoriteAddressResponse(
            id: nextID, label: request.label, address: request.address,
            latitude: request.latitude, longitude: request.longitude
        )
        nextID += 1
        remote.insert(created, at: 0)
        return created
    }

    func deleteFavoriteAddress(id: Int64) async throws {
        if let deleteError { throw deleteError }
        remote.removeAll { $0.id == id }
    }
}

/// 现在登录的账号。`connect` 的 `currentUserID` 读它。
final class FakeSession: @unchecked Sendable {
    var currentUserID: Int64?
}
