//
//  FavoriteAddressService.swift
//  blindRun
//
//  盲人「常用出发地点」的云端那一份（#648）。照 `IncentiveService.swift` 的写法。
//

import Foundation

// MARK: - Endpoints

/// 一个 case 一条完整字面量路径，不许拼接 —— `scripts/validate-spec-coverage.mjs` 只认字符串字面量。
///
/// **仅 BLIND**（后端 `/api/blind/**` 前缀整段 `hasRole("BLIND")`）。
/// 没有 PUT：界面上没有「改名」入口（#817 定稿），没有调用点的方法不加。要加改名时注意后端 PUT 是
/// **全量覆盖**，四个字段都得带（`FavoriteAddressRequest` 本来就是全量的）。
enum FavoriteAddressEndpoint {
    case list
    case create
    case delete(id: Int64)

    var request: EndpointRequest {
        switch self {
        case .list:
            return EndpointRequest(.get, "/api/blind/favorite-addresses")
        case .create:
            return EndpointRequest(.post, "/api/blind/favorite-addresses")
        case .delete(let id):
            return EndpointRequest(.delete, "/api/blind/favorite-addresses/\(id)")
        }
    }
}

// MARK: - Protocol

/// 错误一律抛出去，这一层不吞：收藏写失败要念出来、弹出来（`FavoritePlaceStore` 负责）。
protocol FavoriteAddressServing: Sendable {
    /// 按创建时间倒序。
    func favoriteAddresses() async throws -> [FavoriteAddressResponse]
    /// 到顶 400 `FAVORITE_ADDRESS_LIMIT_EXCEEDED`（后端默认 20 个）。
    func createFavoriteAddress(_ request: FavoriteAddressRequest) async throws -> FavoriteAddressResponse
    /// 不是自己的、或已经不在了：404 `RESOURCE_NOT_FOUND`，两者不区分。
    func deleteFavoriteAddress(id: Int64) async throws
}

// MARK: - Implementation

/// 只选端点、转参数。不重试、不缓存 —— 缓存在 `FavoritePlaceStore`。
struct FavoriteAddressService: FavoriteAddressServing {
    let transport: any APIClientProtocol

    func favoriteAddresses() async throws -> [FavoriteAddressResponse] {
        try await transport.send(FavoriteAddressEndpoint.list.request)
    }

    func createFavoriteAddress(_ request: FavoriteAddressRequest) async throws -> FavoriteAddressResponse {
        try await transport.send(FavoriteAddressEndpoint.create.request, body: request)
    }

    func deleteFavoriteAddress(id: Int64) async throws {
        let _: EmptyResponse = try await transport.send(FavoriteAddressEndpoint.delete(id: id).request)
    }
}
