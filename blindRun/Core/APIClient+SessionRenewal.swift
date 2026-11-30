import Foundation

// MARK: - 401 续期与重试（#391，#875）

extension URLSessionAPIClient {
    /// 需要登录的请求统一从这里过：带上 access 发一次；401 就先续期，续上了用新 access **只重试一次**。
    ///
    /// 续期的三种结果（`SessionRenewalOutcome`）：
    /// - 续上了 → 重试；重试还是 401 就照常抛 `.unauthorized`，不再续第二次。
    /// - 登录已结束 → 抛 `.unauthorized`，调用方照旧交给 `AppState.handleAuthenticatedAPIError`
    ///   （跑步中暂缓，否则登出）。这一层不碰会话。
    /// - 暂时续不了（429 / 5xx / 断网）→ 抛续期那条错误。**不能抛 `.unauthorized`**：
    ///   那会让调用方把一次服务端故障当成登录失效，在跑道上把人踢回登录页。
    ///
    /// 请求被 401 打回 = 服务端在过滤器那一层就拒了、业务没执行，所以 POST 重试一次是安全的。
    func withSessionRenewal<T>(
        requiresAuth: Bool,
        _ send: @MainActor (_ accessToken: String?) async throws -> T
    ) async throws -> T {
        guard requiresAuth else { return try await send(nil) }
        // 需要鉴权却拿不到 Token 时**不发请求**。
        //
        // 旧写法是「没 Token 就静默不带头发出去」，后果是一条闭合的自噬链：
        // 服务端理所当然回 401 → 客户端把它当成「服务端撤销了会话」→ `expireSession()`
        // → `performLocalSessionCleanup()` 清掉 Token → 弹「登录状态已失效」。
        // 于是**本地状态错误被伪装成服务端拒绝**，且清 Token 顺手销毁了现场：
        // 抓包看到的是 401，服务端日志看到的是「没带 Authorization 头」，
        // 两边都指向对方。2026-08-16 排查志愿者登不进去时，这条链把方向带偏了大半天。
        //
        // 空串一并挡住 —— 那是 Keychain 读失败的常见返回值，发出去就是个空的 `Bearer `，
        // 与没带头同样是 401，却更难看出来（`BearerTokenMiddleware` 那边早就挡了，这里漏了）。
        //
        // 上传更该早退：多几 MB 的证件照传上去再被 401 打回，白烧一次流量。
        guard let token = tokenProvider(), !token.isEmpty else {
            throw APIError.missingCredentials
        }
        sessionRenewer?.scheduleRenewalIfDue()
        // 记下发请求时是哪一次登录：401 回来时换了账号的话，绝不能拿新会话的 token 重发这条旧请求。
        let requestEpoch = sessionRenewer?.sessionEpoch
        let response: T
        do {
            response = try await send(token)
        } catch APIError.unauthorized {
            guard let sessionRenewer else { throw APIError.unauthorized }
            return try await renewAndRetry(
                rejectedToken: token, requestEpoch: requestEpoch, renewer: sessionRenewer, send
            )
        }
        // 成功了也要比：请求在路上时换了账号，A 的数据交回去可能被写进 B 的界面状态。
        try Self.ensureSameSession(requestEpoch, renewer: sessionRenewer)
        return response
    }

    /// 401 之后：续期，续上了重试一次。
    ///
    /// 续期器只在它自己返回那一刻比过登录代号。从它返回到这里、以及重试在路上的这段时间里
    /// 仍可能换了账号（#875），所以每个出口（发重试、交回结果、抛错）都按 `requestEpoch` 再比一次。
    private func renewAndRetry<T>(
        rejectedToken: String,
        requestEpoch: UInt64?,
        renewer: SessionTokenRefresher,
        _ send: @MainActor (_ accessToken: String?) async throws -> T
    ) async throws -> T {
        let outcome = await renewer.renewAfterUnauthorized(rejectedAccessToken: rejectedToken, requestEpoch: requestEpoch)
        switch outcome {
        case .renewed(let renewedToken):
            try Self.ensureSameSession(requestEpoch, renewer: renewer)
            let response: T
            do {
                response = try await send(renewedToken)
            } catch APIError.unauthorized where renewer.sessionEpoch != requestEpoch {
                throw Self.sessionChangedError
            }
            try Self.ensureSameSession(requestEpoch, renewer: renewer)
            return response
        case .invalid:
            try Self.ensureSameSession(requestEpoch, renewer: renewer)
            throw APIError.unauthorized
        case .unavailable(let error):
            try Self.ensureSameSession(requestEpoch, renewer: renewer)
            throw error
        case .sessionChanged:
            throw Self.sessionChangedError
        }
    }

    /// 被拒的请求属于上一次登录时抛这个，与续期器回 `.sessionChanged` 时同一种结果。
    /// **不能**抛 `.unauthorized`：`SessionAwareAPIClient` 会据此 `handleAuthenticatedAPIError`，踢掉的是新登录的那个人。
    private static var sessionChangedError: APIError { .networkError(CancellationError()) }

    /// 发请求之后换了账号（`sessionEpoch` 对不上）就抛 `sessionChangedError`。没有续期器时不判。
    private static func ensureSameSession(_ requestEpoch: UInt64?, renewer: SessionTokenRefresher?) throws {
        guard let renewer, renewer.sessionEpoch != requestEpoch else { return }
        throw sessionChangedError
    }
}
