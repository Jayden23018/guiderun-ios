//
//  AuthService.swift
//  blindRun
//
//  领域 service 层的第一片：认证·会话。**其余几片照这个文件抄。**
//

import Foundation

// MARK: - Endpoints

/// 认证·会话片用到的全部端点。
///
/// **一个 case 一条完整字面量路径**，不许拼接 —— `scripts/validate-spec-coverage.mjs`
/// 只认字符串字面量，拼出来的路径它扫不到，于是这条端点就再也不会跟后端契约对撞。
/// 带参数的写成插值（`"/api/users/\(userId)"`），脚本会归一成 `{param}`。
///
/// 边界按**数据归属**划：这一片管「会话本身」——登录、当前身份、令牌、注销。
///
/// `hydrate` 用到的四条资料端点（`blindProfile` / `emergencyContacts` /
/// `volunteerProfile` / `volunteerRegistrationStatus`）曾经暂放在这里，
/// 档案片落地时已按原计划搬进 `ProfileEndpoint`。**一条端点只能有一个 owner** ——
/// 两片都留一份，就等于给同一条路径造了两个会各自漂移的定义。
enum AuthEndpoint {
    case sendVerificationCode
    case verifyCode
    case currentUser
    /// refresh token 续期（#391）。**必须 requiresAuth: false**：access 过期时正要调它，
    /// 而且 refresh token 当 Bearer 用一律 401 —— 它只走请求体。
    case refreshSession
    case logout
    case deleteAccount(userId: Int64)
    case legalLinks
    /// 功能开关。挂在这里的理由同 `legalLinks`：它是**无角色的通用配置**，
    /// 不属于任何一片领域 service。盲人要 `partnerStreakEnabled`、志愿者要另外两个，
    /// 放进 incentive 片会让 auth 之外的两侧都得绕道拿一个跟激励无关的配置。
    case featureFlags
    case ruleParams
    case appVersionRequirements
    case missedNotifications
    /// 注销账号前的进行中订单预检。挂在这里是因为它只服务账号注销这一条流程。
    case accountDeletionOrderPreflight
    case registerDeviceToken
    case unregisterDeviceToken
    /// 实时活动的 push-to-start token（iOS 17.2+，backend#950）。挂在设备行上，所以和 APNs 设备令牌放一起。
    case liveActivityStartToken

    var request: EndpointRequest {
        switch self {
        case .sendVerificationCode:
            // 未登录时打，必须 requiresAuth: false。
            return EndpointRequest(.post, "/api/auth/send-code", requiresAuth: false)
        case .verifyCode:
            return EndpointRequest(.post, "/api/auth/verify-code", requiresAuth: false)
        case .currentUser:
            return EndpointRequest(.get, "/api/auth/me")
        case .refreshSession:
            return EndpointRequest(.post, "/api/auth/refresh", requiresAuth: false)
        case .logout:
            return EndpointRequest(.post, "/api/auth/logout")
        case .deleteAccount(let userId):
            return EndpointRequest(.delete, "/api/users/\(userId)")
        case .legalLinks:
            // **必须 requiresAuth: false** —— 后端 permitAll，App Store 审核员是未登录状态。
            return EndpointRequest(.get, "/api/misc/legal-links", requiresAuth: false)
        case .featureFlags:
            // 与 `legalLinks` 相反：**需要登录**（后端刻意不放进 permitAll —— 未登录的人拿它没有用途），
            // 但同样不限角色。
            return EndpointRequest(.get, "/api/config/features")
        case .ruleParams:
            // 同 `featureFlags`：需要登录、不限角色（契约 `GET /api/config/rules`）。
            return EndpointRequest(.get, "/api/config/rules")
        case .appVersionRequirements:
            // **必须 requiresAuth: false**：强制更新要拦住还没登录的人，token 过期时也要能读。
            return EndpointRequest(.get, "/api/config/app-version", requiresAuth: false)
        case .missedNotifications:
            return EndpointRequest(.get, "/api/notifications/since")
        case .accountDeletionOrderPreflight:
            return EndpointRequest(.get, "/api/orders/mine")
        case .registerDeviceToken:
            return EndpointRequest(.post, "/api/devices/apns")
        case .unregisterDeviceToken:
            return EndpointRequest(.delete, "/api/devices/apns")
        case .liveActivityStartToken:
            return EndpointRequest(.post, "/api/devices/live-activity-start-token")
        }
    }
}

// MARK: - Protocol

/// 认证·会话片对外的全部能力。
///
/// **每个方法都必须有生产调用点**（数量当场数 protocol，别写在这里 —— 写死的数字加一个方法就过期）。
/// 没有调用点的方法当场删 —— service 层的价值是收敛调用点，不是先摆一层空壳。
///
/// 错误一律 `throws` 抛出去，**这一层不吞**。谁负责渲染谁 catch：
/// 吞在 service 里的错误在 UI 上表现成「点了没反应」，对盲人端就是事故。
protocol AuthServing: Sendable {
    // 登录
    func sendVerificationCode(phone: String) async throws -> SendCodeResponse
    func verifyCode(phone: String, code: String) async throws -> LoginResponse

    // 会话
    func currentUser() async throws -> CurrentUserResponse
    /// 只由 `SessionTokenRefresher` 调（经 `AppState` 接线），业务代码不直接用。
    func refreshSession(refreshToken: String) async throws -> LoginResponse
    func logout() async throws -> LogoutResponse
    func deleteAccount(userId: Int64) async throws -> DeleteAccountResponse
    func legalLinks() async throws -> LegalLinksResponse
    func featureFlags() async throws -> FeatureFlagsResponse
    func ruleParams() async throws -> RuleParamsResponse
    func appVersionRequirements() async throws -> AppVersionResponse
    /// 返回**一页**，不是全部。`hasMore` 与游标推进由调用方负责 ——
    /// 这一层不做循环，否则「补读上限」这个产品判断就落在了 service 里。
    func missedNotifications(after: String) async throws -> MissedNotificationPage
    func accountDeletionOrderPreflight() async throws -> PagedOrderResponse

    // 设备令牌
    func registerDeviceToken(_ token: String) async throws
    func unregisterDeviceToken(_ token: String) async throws
    /// 上传实时活动的 push-to-start token。登出时 `DELETE /api/devices/apns` 会连它一起删。
    func registerLiveActivityStartToken(deviceToken: String, pushToStartToken: String) async throws
}

// MARK: - Implementation

/// 唯一的生产实现。**只做两件事**：选端点、转参数。
///
/// 不做重试、不做缓存、不做错误分类 —— 那些属于调用方或 `APIClient`。
/// 这一层多一个判断，就多一处「Mock 和真实后端行为不一样」的来源。
struct AuthService: AuthServing {
    let transport: any APIClientProtocol

    init(transport: any APIClientProtocol) {
        self.transport = transport
    }

    func sendVerificationCode(phone: String) async throws -> SendCodeResponse {
        try await transport.send(
            AuthEndpoint.sendVerificationCode.request,
            body: SendCodeRequest(phone: phone)
        )
    }

    func verifyCode(phone: String, code: String) async throws -> LoginResponse {
        try await transport.send(
            AuthEndpoint.verifyCode.request,
            body: VerifyCodeRequest(phone: phone, code: code)
        )
    }

    func currentUser() async throws -> CurrentUserResponse {
        try await transport.send(AuthEndpoint.currentUser.request)
    }

    func refreshSession(refreshToken: String) async throws -> LoginResponse {
        try await transport.send(
            AuthEndpoint.refreshSession.request,
            body: RefreshTokenRequest(refreshToken: refreshToken)
        )
    }

    func logout() async throws -> LogoutResponse {
        try await transport.send(AuthEndpoint.logout.request)
    }

    func deleteAccount(userId: Int64) async throws -> DeleteAccountResponse {
        try await transport.send(AuthEndpoint.deleteAccount(userId: userId).request)
    }

    func legalLinks() async throws -> LegalLinksResponse {
        try await transport.send(AuthEndpoint.legalLinks.request)
    }

    func featureFlags() async throws -> FeatureFlagsResponse {
        try await transport.send(AuthEndpoint.featureFlags.request)
    }

    func ruleParams() async throws -> RuleParamsResponse {
        try await transport.send(AuthEndpoint.ruleParams.request)
    }

    func appVersionRequirements() async throws -> AppVersionResponse {
        try await transport.send(AuthEndpoint.appVersionRequirements.request)
    }

    func missedNotifications(after: String) async throws -> MissedNotificationPage {
        try await transport.send(
            AuthEndpoint.missedNotifications.request,
            query: ["after": after]
        )
    }

    func accountDeletionOrderPreflight() async throws -> PagedOrderResponse {
        try await transport.send(
            AuthEndpoint.accountDeletionOrderPreflight.request,
            query: ["page": "0", "size": "100"]
        )
    }

    func registerDeviceToken(_ token: String) async throws {
        let _: EmptyResponse = try await transport.send(
            AuthEndpoint.registerDeviceToken.request,
            body: ApnsTokenRequest(deviceToken: token)
        )
    }

    /// `DELETE` **带 body** —— `APIClientProtocol.delete(_:)` 便捷式没有 body 参数，
    /// 这一条正是 `send(_:body:)` 存在的理由。
    func unregisterDeviceToken(_ token: String) async throws {
        let _: EmptyResponse = try await transport.send(
            AuthEndpoint.unregisterDeviceToken.request,
            body: ApnsTokenRequest(deviceToken: token)
        )
    }

    func registerLiveActivityStartToken(deviceToken: String, pushToStartToken: String) async throws {
        let _: EmptyResponse = try await transport.send(
            AuthEndpoint.liveActivityStartToken.request,
            body: LiveActivityStartTokenRequest(deviceToken: deviceToken, pushToStartToken: pushToStartToken)
        )
    }
}
