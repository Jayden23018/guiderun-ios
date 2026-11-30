import Foundation

/// `POST /api/blind/favorite-addresses` 的请求体（后端 `FavoriteAddressRequest`）。
///
/// 四个字段**每次都带**：同一个结构体也是 PUT 的请求体，后端 PUT 是全量覆盖，不传的字段会被清空。
/// 坐标不做成可选：iOS 只收藏已经解析出坐标的地点（`FavoritePlaceStore` 的全部价值就在坐标），
/// 后端允许的「有地址无坐标」这边造不出来。
struct FavoriteAddressRequest: Codable, Sendable, Equatable {
    let label: String
    let address: String
    let latitude: Double
    let longitude: Double

    /// 后端 `@Size(max = 20)` / `@Size(max = 255)`。Java 按 UTF-16 码元数，所以这里也按 UTF-16 截，
    /// 按 `Character` 截会让带 emoji 的名字在后端多出一位、整条 400。
    static let labelMaxLength = 20
    static let addressMaxLength = 255

    /// 从一条收藏造请求体。`title` 进 `label`（截到 20），`addressText` 进 `address`；
    /// 从「最近跑过」收藏的地点没有地址，而后端 `address` 必填，就拿名字补上。
    init(place: ResolvedPlace) {
        let title = place.title.trimmed
        label = Self.truncated(title, toUTF16: Self.labelMaxLength)
        address = Self.truncated(place.addressText.trimmed.nilIfBlank ?? title, toUTF16: Self.addressMaxLength)
        latitude = place.latitude
        longitude = place.longitude
    }

    init(label: String, address: String, latitude: Double, longitude: Double) {
        self.label = label
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
    }

    static func truncated(_ text: String, toUTF16 limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        var result = ""
        for character in text {
            guard result.utf16.count + String(character).utf16.count <= limit else { break }
            result.append(character)
        }
        return result
    }
}

/// `GET/POST /api/blind/favorite-addresses` 的一条（后端 `FavoriteAddressResponse`）。
///
/// `label` / `address` 写成可选、坐标照契约可空：缺一样的条目在 `FavoritePlaceStore` 里跳过，
/// 不让一条坏数据把整份列表解码失败（AGENTS.md「解码遇未知值不许整条崩」同一口径）。
/// `createdAt` 不解：列表已经按它倒序给出，客户端用不到这个值。
struct FavoriteAddressResponse: Codable, Sendable, Equatable {
    let id: Int64
    let label: String?
    let address: String?
    let latitude: Double?
    let longitude: Double?
}
