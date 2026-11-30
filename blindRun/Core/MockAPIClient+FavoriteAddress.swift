//
//  MockAPIClient+FavoriteAddress.swift
//  blindRun
//
//  盲人常用出发地点（#648）。照后端 `FavoriteAddressService` 写：到顶 400、不是自己的 404、必填与长度校验。
//

import Foundation

extension MockAPIClient {

    /// 一个 case 只认一条完整路径，与后端 `FavoriteAddressController` 的三个方法一一对应（没有 PUT：App 不调）。
    func routeFavoriteAddress(
        method: HTTPMethod,
        path: String,
        body: (any Encodable & Sendable)?
    ) throws -> Any? {
        if path == "/api/blind/favorite-addresses" {
            if method == .get { return favoriteAddresses }
            if method == .post { return try handleCreateFavoriteAddress(body: body) }
        }
        if method == .delete,
           path.hasPrefix("/api/blind/favorite-addresses/"),
           let id = Int64(path.replacingOccurrences(of: "/api/blind/favorite-addresses/", with: "")) {
            return try handleDeleteFavoriteAddress(id: id)
        }
        return nil
    }

    private func handleCreateFavoriteAddress(body: (any Encodable & Sendable)?) throws -> FavoriteAddressResponse {
        guard let data = try? JSONEncoder().encode(MockAnyEncodable(body)),
              let request = try? JSONDecoder().decode(FavoriteAddressRequest.self, from: data) else {
            throw APIError.serverError(ErrorResponse(code: "BAD_REQUEST", message: "请求格式错误"))
        }
        let label = request.label.trimmed
        let address = request.address.trimmed
        // 后端 `@NotBlank` + `@Size`，校验失败走 400 BAD_REQUEST。
        guard !label.isEmpty, label.utf16.count <= FavoriteAddressRequest.labelMaxLength else {
            throw APIError.serverError(ErrorResponse(code: "BAD_REQUEST", message: "名称不能为空，最多 20 个字"))
        }
        guard !address.isEmpty, address.utf16.count <= FavoriteAddressRequest.addressMaxLength else {
            throw APIError.serverError(ErrorResponse(code: "BAD_REQUEST", message: "地址不能为空，最多 255 个字"))
        }
        guard favoriteAddresses.count < Self.mockFavoriteAddressLimit else {
            throw APIError.serverError(ErrorResponse(
                code: "FAVORITE_ADDRESS_LIMIT_EXCEEDED",
                message: "最多只能收藏 \(Self.mockFavoriteAddressLimit) 个地址，请先删除不用的"
            ))
        }
        let created = FavoriteAddressResponse(
            id: nextFavoriteAddressId,
            label: label,
            address: address,
            latitude: request.latitude,
            longitude: request.longitude
        )
        nextFavoriteAddressId += 1
        favoriteAddresses.insert(created, at: 0)
        return created
    }

    private func handleDeleteFavoriteAddress(id: Int64) throws -> EmptyResponse {
        guard favoriteAddresses.contains(where: { $0.id == id }) else {
            throw APIError.serverError(ErrorResponse(code: "RESOURCE_NOT_FOUND", message: "常用地址不存在"))
        }
        favoriteAddresses.removeAll { $0.id == id }
        return EmptyResponse()
    }
}
