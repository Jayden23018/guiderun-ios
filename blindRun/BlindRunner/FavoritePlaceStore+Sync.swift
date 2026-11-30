import Foundation

/// `add` 的结果。页面按它决定念什么、要不要弹提示。
enum FavoritePlaceAddition: Equatable {
    case added
    /// 同一个点已经收藏过（按坐标判）。调用方照常设默认。
    case alreadySaved
    /// 演示坐标、没有名字。
    case notCollectable
    /// 本机满 10 个，或云端回 `FAVORITE_ADDRESS_LIMIT_EXCEEDED`。念「先删一个」，不念「保存失败」。
    case full
    /// 上一个写还没回来。
    case busy
    /// 请求失败，带可朗读的原因。
    case failed(String)
    /// 请求在路上时登出、换了账号或任务被取消。结果已丢弃，页面也已不在，不念不弹。
    case abandoned
}

/// `remove` 的结果。
enum FavoritePlaceRemoval: Equatable {
    case removed(wasDefault: Bool)
    case notFound
    case busy
    case failed(String)
    /// 同 `FavoritePlaceAddition.abandoned`。
    case abandoned
}

/// 登录的盲人以后端为准、本机作离线缓存（#648）。规格见 `openspec/changes/sync-favorite-start-places-with-backend`。
///
/// - 写：先云端，成功后才改缓存。失败不动缓存，原因交给页面念出来、弹出来。
/// - 读：`refresh()` 拉云端列表换掉缓存；拉不到就留着缓存，不打扰用户。
/// - 迁移：这个账号在这台设备上第一次拉取时，把本机有、云端没有（按坐标判）的收藏传上去。
///   全部传完才记「迁移过了」；没传上的留在本机，下次拉取再传。记过之后列表完全以云端为准。
extension FavoritePlaceStore {

    // MARK: - 写

    /// 收藏一个地点。没接后端时（单测、UI 测试种子）只写本机。
    func add(_ place: ResolvedPlace) async -> FavoritePlaceAddition {
        guard Self.isCollectable(place) else { return .notCollectable }
        guard !contains(place) else { return .alreadySaved }
        // 满了不再挤掉最旧的一条：现在挤掉 = 删掉云端数据，用户不知道。
        guard places.count < Self.capacity else { return .full }
        guard let backend else {
            insertLocally(place, serverID: nil)
            writeGeneration += 1
            return .added
        }
        guard !isWriting else { return .busy }
        isWriting = true
        defer { isWriting = false }
        do {
            let created = try await backend.service.createFavoriteAddress(FavoriteAddressRequest(place: place))
            // 回来时已登出（清过盘）或换了账号：不写盘，否则上一个人的地点会被写回、再传给下一个账号。
            guard isConnectedAccountCurrent else { return .abandoned }
            if !contains(place) { insertLocally(place, serverID: created.id) }
            writeGeneration += 1
            return .added
        } catch {
            if (error as? APIError)?.errorCode == .favoriteAddressLimitExceeded { return .full }
            return .failed(Self.readableMessage(for: error))
        }
    }

    /// 删掉一条收藏。云端已经没有这一条（404）算删成功。
    func remove(id: String) async -> FavoritePlaceRemoval {
        guard places.contains(where: { $0.id == id }) else { return .notFound }
        if let backend {
            guard !isWriting else { return .busy }
            // 没有云端 id = 还没传上去，只删本机这一份。
            if let serverID = serverIDs[id] {
                isWriting = true
                defer { isWriting = false }
                do {
                    try await backend.service.deleteFavoriteAddress(id: serverID)
                } catch let error where Self.isAlreadyGone(error) {
                    // 别的设备先删了，照删成功处理。
                } catch {
                    return .failed(Self.readableMessage(for: error))
                }
                guard isConnectedAccountCurrent else { return .abandoned }
            }
        }
        writeGeneration += 1
        return .removed(wasDefault: removeLocally(id: id))
    }

    // MARK: - 读与迁移

    /// 首页每次出现调一次：接上现在登录的账号再拉。没登录就不接，只用本机这份。
    func refresh(connectingTo appState: AppState) async {
        if let userID = appState.userId {
            connect(service: appState.favoriteAddresses, userID: userID) { [weak appState] in appState?.userId }
        }
        await refresh()
    }

    /// 拉云端列表换掉缓存，必要时先迁移。拉不到（离线、后端错）就什么也不改。
    func refresh() async {
        guard let backend, !isWriting, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let generation = writeGeneration
        guard let response = try? await backend.service.favoriteAddresses() else { return }
        // 拉取在路上时用户加过或删过：这份列表已经旧了，下次进首页再拉。
        guard generation == writeGeneration, isConnectedAccountCurrent else { return }

        var remote = Self.cachedEntries(from: response)
        var pending: [ResolvedPlace] = []
        var migratedUsers = Self.readJSON(Set<Int64>.self, named: Self.migratedUsersFileName, in: storageDirectory) ?? []
        if !migratedUsers.contains(backend.userID) {
            let remoteIDs = Set(remote.map(\.place.id))
            // 有云端 id 却不在云端列表里的 = 别的设备删掉了，不再传。
            // 演示坐标、没名字的老数据不传：前者不是真实地点，后者后端 400、会让迁移永远记不上。
            let localOnly = places.filter {
                !remoteIDs.contains($0.id) && serverIDs[$0.id] == nil && Self.isCollectable($0)
            }
            guard !isWriting else { return }
            isWriting = true
            let result = await upload(localOnly, using: backend.service)
            isWriting = false
            // 中途登出、换号或被取消：整体作废，什么也不写。已经传上去的几条下次拉取时在云端列表里，按坐标认得出。
            guard let uploaded = result, isConnectedAccountCurrent else { return }
            remote = uploaded.created + remote
            pending = uploaded.failed
            if pending.isEmpty {
                migratedUsers.insert(backend.userID)
                Self.writeJSON(migratedUsers, named: Self.migratedUsersFileName, in: storageDirectory)
            }
        }
        guard generation == writeGeneration else { return }

        var seen = Set<String>()
        var mergedPlaces: [ResolvedPlace] = []
        var mergedIDs: [String: Int64] = [:]
        for entry in remote where seen.insert(entry.place.id).inserted {
            mergedPlaces.append(entry.place)
            mergedIDs[entry.place.id] = entry.serverID
        }
        for place in pending where seen.insert(place.id).inserted {
            mergedPlaces.append(place)
        }
        replaceLocally(with: mergedPlaces, serverIDs: mergedIDs)
    }

    /// 这个账号在这台设备上迁移过没有。
    func hasMigrated(userID: Int64) -> Bool {
        (Self.readJSON(Set<Int64>.self, named: Self.migratedUsersFileName, in: storageDirectory) ?? []).contains(userID)
    }

    // MARK: - 纯函数

    /// 云端一条 → 缓存一条。缺名字或缺坐标的跳过：没有坐标就得重新解析地名，正是收藏要免掉的那一步。
    /// 地址与名字相同（上传时拿名字补的必填项）就当没有地址，免得列表副标题把名字再念一遍。
    static func cachedEntries(from response: [FavoriteAddressResponse]) -> [(place: ResolvedPlace, serverID: Int64)] {
        response.compactMap { item in
            guard let title = item.label?.trimmed.nilIfBlank,
                  let latitude = item.latitude,
                  let longitude = item.longitude else { return nil }
            let address = item.address?.trimmed ?? ""
            let place = normalized(ResolvedPlace(
                id: "",
                title: title,
                addressText: address == title ? "" : address,
                latitude: latitude,
                longitude: longitude,
                source: .manual
            ))
            return (place, item.id)
        }
    }

    /// 最早的先传，传完云端按创建时间倒序时，新老顺序和本机一致。
    /// - Returns: nil = 中途登出、换号或被取消。每条发出前都核对：请求在发出那一刻才取 token，
    ///   换号后接着发就是把上一个人的地点传进下一个人的账号。
    private func upload(
        _ places: [ResolvedPlace],
        using service: any FavoriteAddressServing
    ) async -> (created: [(place: ResolvedPlace, serverID: Int64)], failed: [ResolvedPlace])? {
        var created: [(place: ResolvedPlace, serverID: Int64)] = []
        var failed: [ResolvedPlace] = []
        for place in places.reversed() {
            guard isConnectedAccountCurrent else { return nil }
            if let response = try? await service.createFavoriteAddress(FavoriteAddressRequest(place: place)) {
                created.insert((place, response.id), at: 0)
            } else {
                failed.insert(place, at: 0)
            }
        }
        return (created, failed)
    }

    static func isAlreadyGone(_ error: Error) -> Bool {
        guard let apiError = error as? APIError else { return false }
        if case .unknown(statusCode: 404) = apiError { return true }
        return apiError.errorCode == .resourceNotFound || apiError.errorCode == .notFound
    }

    static func readableMessage(for error: Error) -> String {
        (error as? APIError)?.localizedMessage ?? BlindStartPlaceCopy.networkFailure
    }
}
