import Foundation
import OSLog

// `AsyncLoadState` moved to `Shared/RemoteContent.swift` (#863).

// MARK: - Privacy-safe Network Diagnostics

enum NetworkDiagnosticStage: String, Sendable {
    case response
    case transportFailure
    case decodingFailure
    case cancelled
}

struct NetworkDiagnosticEvent: Sendable, Equatable {
    let requestID: String
    let endpointCategory: String
    let statusCode: Int?
    let durationMilliseconds: Int
    let stage: NetworkDiagnosticStage
}

actor NetworkDiagnosticRecorder {
    static let shared = NetworkDiagnosticRecorder()

    private let logger = Logger(subsystem: "com.culiu-tech.blindrun", category: "network")
    private var events: [NetworkDiagnosticEvent] = []
    private let capacity = 50

    func record(_ event: NetworkDiagnosticEvent) {
        events.append(event)
        if events.count > capacity {
            events.removeFirst(events.count - capacity)
        }
        logger.info(
            "request=\(event.requestID, privacy: .public) endpoint=\(event.endpointCategory, privacy: .public) stage=\(event.stage.rawValue, privacy: .public) status=\(event.statusCode ?? -1, privacy: .public) durationMs=\(event.durationMilliseconds, privacy: .public)"
        )
    }

    func snapshot() -> [NetworkDiagnosticEvent] { events }

    #if DEBUG
    func resetForTesting() { events.removeAll(keepingCapacity: false) }
    #endif
}

// MARK: - HTTP Method

enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

// MARK: - API Error

enum APIError: Error, Sendable {
    case serverError(ErrorResponse)
    case rateLimited(RateLimitInfo)
    case unauthorized
    /// 需要鉴权的请求，但本地根本没有 Token —— **客户端状态错误，不是服务端拒绝**。
    ///
    /// 刻意与 `.unauthorized` 分开：`AppState.handleAuthenticatedAPIError` 只认后者，
    /// 于是这条**不会**触发 `expireSession()`。原因见下面 `request` 里那段注释——
    /// 把两者混为一谈会让「本地没 Token」伪装成「服务端撤销了会话」，
    /// 然后清掉 Token 把现场毁掉。
    case missingCredentials
    case networkError(Error)
    case decodingError(Error)
    case invalidURL
    case unknown(statusCode: Int)

    var localizedMessage: String {
        switch self {
        case .serverError(let response):
            if let code = response.errorCode {
                if code.prefersServerMessage, let message = response.message.nilIfBlank {
                    return [message, code.serverMessageSupplement].compactMap { $0 }.joined(separator: "。")
                }
                return code.localizedMessage
            }
            // 不认识的码念后端 message —— 旧版本 App 遇到后端新加的码时也走这里。
            return response.message
        case .rateLimited(let info):
            if let seconds = info.retryAfterSeconds {
                return "\(info.message) 请在\(seconds)秒后重试。"
            }
            return info.message
        case .unauthorized:
            return "登录已过期，请重新登录。"
        case .missingCredentials:
            // 刻意不写「登录已过期」：过期是服务端说的，这条是本地压根没有凭据。
            // 两句话看起来差不多，但排查时指向的方向完全相反。
            return "本地登录信息缺失，请退出后重新登录。"
        case .networkError(let underlying):
            return Self.networkFailureMessage(underlying) // 各类各说，见 `APIError+ServerUnavailable.swift`
        case .decodingError:
            return "服务暂时不可用，请稍后重试。"
        case .invalidURL:
            return "请求地址无效。"
        case .unknown(let statusCode):
            return Self.isServerSideStatus(statusCode) ? Self.serverUnavailableMessage : "未知错误 (\(statusCode))，请稍后重试。"
        }
    }

    /// 从 .serverError 关联值解出后端 errorCode；其他 case 返回 nil。
    /// ponytail: 只有 serverError 携带后端 errorCode，统一暴露一个计算属性避免各调用点重复 switch。
    var errorCode: ErrorCode? {
        if case .serverError(let response) = self {
            return response.errorCode
        }
        return nil
    }
}

// MARK: - API Client Protocol

protocol APIClientProtocol: Sendable {
    /// 通用请求方法。
    /// - Note: 泛型约束使用 Decodable（非 Decodable & Sendable），
    ///   因为项目设置 SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor 会导致
    ///   自动合成的 Decodable 一致性与 Sendable 产生 actor isolation 冲突。
    func request<T: Decodable>(
        method: HTTPMethod,
        path: String,
        query: [String: String]?,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool
    ) async throws -> T

    func upload<T: Decodable>(
        path: String,
        query: [String: String]?,
        fields: [String: String]?,
        files: [MultipartFile],
        requiresAuth: Bool
    ) async throws -> T
}

struct MultipartFile: Sendable {
    let fieldName: String
    let fileName: String
    let mimeType: String
    let data: Data
}

extension APIClientProtocol {
    func get<T: Decodable>(
        _ path: String,
        query: [String: String]? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        try await request(method: .get, path: path, query: query, body: nil, requiresAuth: requiresAuth)
    }

    func post<T: Decodable>(
        _ path: String,
        body: (any Encodable & Sendable)? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        try await request(method: .post, path: path, query: nil, body: body, requiresAuth: requiresAuth)
    }

    func put<T: Decodable>(
        _ path: String,
        body: (any Encodable & Sendable)? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        try await request(method: .put, path: path, query: nil, body: body, requiresAuth: requiresAuth)
    }

    func delete<T: Decodable>(
        _ path: String,
        requiresAuth: Bool = true
    ) async throws -> T {
        try await request(method: .delete, path: path, query: nil, body: nil, requiresAuth: requiresAuth)
    }

    func upload<T: Decodable>(
        _ path: String,
        query: [String: String]? = nil,
        fields: [String: String]? = nil,
        files: [MultipartFile],
        requiresAuth: Bool = true
    ) async throws -> T {
        try await upload(path: path, query: query, fields: fields, files: files, requiresAuth: requiresAuth)
    }

    /// 领域 service 层的入口：方法与路径一起由 `EndpointRequest` 给出。
    ///
    /// 与上面几个便捷式**并列**、不替代它们 —— 迁移是一片一片走的，
    /// 还没迁的调用点继续用 `get` / `post`。
    /// `query` 不进 `EndpointRequest`：路径是端点的固有属性，query 是每次调用才定的。
    func send<T: Decodable>(
        _ endpoint: EndpointRequest,
        body: (any Encodable & Sendable)? = nil,
        query: [String: String]? = nil
    ) async throws -> T {
        try await request(
            method: endpoint.method,
            path: endpoint.path,
            query: query,
            body: body,
            requiresAuth: endpoint.requiresAuth
        )
    }

    /// multipart 版本的 `send`。
    ///
    /// `upload` 只有 POST 一种语义，所以 `endpoint.method` 在这里不参与构造 ——
    /// 端点表里照样写 `.post`，别改成别的，否则读端点表的人会以为这条走的是另一个方法。
    func send<T: Decodable>(
        _ endpoint: EndpointRequest,
        files: [MultipartFile],
        fields: [String: String]? = nil
    ) async throws -> T {
        try await upload(
            path: endpoint.path,
            query: nil,
            fields: fields,
            files: files,
            requiresAuth: endpoint.requiresAuth
        )
    }
}

// MARK: - URLSession API Client

final class URLSessionAPIClient: APIClientProtocol, @unchecked Sendable {
    private let baseURL: URL
    private let session: URLSession
    /// 非 private：续期与重试在 `APIClient+SessionRenewal.swift`。
    let tokenProvider: @Sendable () -> String?
    /// 401 时先续期再重试一次、发请求时顺手主动续期（#391）。nil = 不续期（锁屏卡以外的独立用法、测试）。
    let sessionRenewer: SessionTokenRefresher?

    /// 非 private：`APIClientCachePolicyTests` 要读它的 configuration 守住下面那条缓存设置。
    static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default

        // 🚨 API 请求一律不走 HTTP 缓存。真正咬人的不是响应体，是**永久重定向**（301/308）：
        // CFNetwork 会按 URL 把它存进 `URLCache.shared`，之后每次请求这个 URL 都在本地直接改写、
        // **根本不再问服务器**，而跨 scheme 改写（http→https）是标准的凭证剥离场景 ——
        // `Authorization` 被丢掉，后端收到一个没鉴权的请求返 401，App 渲染成「登录已过期」。
        //
        // 2026-08-16 线上 P0（后端 ISSUES N96）：8 月 15 日 Nginx 短暂对 80 端口开过
        // `return 308 https://`（N95），那一小时里被请求过的 URL 就此在设备上留下永久重定向。
        // 服务端回滚之后**故障仍在**，因为重放发生在客户端；而且只有那段时间访问过的 URL 中招 ——
        // 于是表现为「志愿者登不进去、盲人一切正常」，看上去像账号或权限问题，查了整整一天。
        // 重装 App 也不管用：`devicectl install` / Xcode Run 都是升级安装，App 容器原样保留。
        //
        // 把缓存摘掉，这条链的**客户端一侧**就断了：查不到缓存条目 = 不会本地改写 = 头不会丢。
        // 已中招的设备升级后即刻恢复，不需要用户删 App —— 这是本修复的重点。
        // ponytail: 只关这一个 session 的缓存，不动 `URLCache.shared`（它还给别处用）。
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        // 15 而不是 10：`/api/orders/voice/parse` 现在每次都调大模型（后端实测 3.4~4.3 秒，
        // 服务端兜底 8 秒），10 秒的 idle 超时会先于向导自己的 12 秒上限炸掉，用户听到的就成了
        // 一句网络错误而不是「没能把你说的话转成预约内容」。15 > 12，让向导那层先响。
        //
        // ponytail: 全局调值，不给单条请求传超时。后者要改 `APIClientProtocol.request` 签名，
        // 牵动两个实现 + 测试里所有 stub —— 一个 idle 超时不值那么大的面。
        // 上限：真需要按端点分档（例如上传要更长）时再抽参数，别在这里叠特例。
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        return decoder
    }()

    init(
        baseURL: URL,
        session: URLSession = URLSessionAPIClient.defaultSession,
        tokenProvider: @escaping @Sendable () -> String?,
        sessionRenewer: SessionTokenRefresher? = nil
    ) {
        self.baseURL = baseURL
        self.session = session
        self.tokenProvider = tokenProvider
        self.sessionRenewer = sessionRenewer
    }

    func request<T: Decodable>(
        method: HTTPMethod,
        path: String,
        query: [String: String]?,
        body: (any Encodable & Sendable)?,
        requiresAuth: Bool
    ) async throws -> T {
        let endpointCategory = Self.endpointCategory(for: path)
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: true)

        if let query, !query.isEmpty {
            components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }

        guard let url = components?.url else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body {
            request.httpBody = try encoder.encode(body)
        }

        return try await withSessionRenewal(requiresAuth: requiresAuth) { accessToken in
            var request = request
            if let accessToken {
                request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            }
            return try await self.performOnce(request, endpointCategory: endpointCategory)
        }
    }

    /// 发一次、按状态码分类。401 只抛 `.unauthorized`，续期与重试在 `withSessionRenewal`。
    private func performOnce<T: Decodable>(_ request: URLRequest, endpointCategory: String) async throws -> T {
        let diagnosticID = String(UUID().uuidString.prefix(8))
        let diagnosticStart = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            await recordDiagnostic(
                id: diagnosticID,
                endpointCategory: endpointCategory,
                statusCode: nil,
                startedAt: diagnosticStart,
                stage: error is CancellationError ? .cancelled : .transportFailure
            )
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.unknown(statusCode: -1)
        }

        await recordDiagnostic(
            id: diagnosticID,
            endpointCategory: endpointCategory,
            statusCode: httpResponse.statusCode,
            startedAt: diagnosticStart,
            stage: .response
        )

        return try await decodeResponse(
            data: data,
            httpResponse: httpResponse,
            diagnosticID: diagnosticID,
            endpointCategory: endpointCategory,
            startedAt: diagnosticStart
        )
    }

    // MARK: - Multipart Upload

    func upload<T: Decodable>(
        path: String,
        query: [String: String]? = nil,
        fields: [String: String]? = nil,
        files: [MultipartFile],
        requiresAuth: Bool = true
    ) async throws -> T {
        let endpointCategory = Self.endpointCategory(for: path)
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: true)

        if let query, !query.isEmpty {
            components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }

        guard let url = components?.url else {
            throw APIError.invalidURL
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        var body = Data()
        for (name, value) in (fields ?? [:]).sorted(by: { $0.key < $1.key }) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append(value.data(using: .utf8) ?? Data())
            body.append("\r\n".data(using: .utf8)!)
        }
        for file in files {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(file.fieldName)\"; filename=\"\(file.fileName)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(file.mimeType)\r\n\r\n".data(using: .utf8)!)
            body.append(file.data)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        return try await withSessionRenewal(requiresAuth: requiresAuth) { accessToken in
            var request = request
            if let accessToken {
                request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            }
            return try await self.performUploadOnce(request, endpointCategory: endpointCategory)
        }
    }

    private func performUploadOnce<T: Decodable>(_ request: URLRequest, endpointCategory: String) async throws -> T {
        // 上传只在解码失败时留诊断记录（与 `performOnce` 共用 `decodeResponse`）。
        let diagnosticID = String(UUID().uuidString.prefix(8))
        let diagnosticStart = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.unknown(statusCode: -1)
        }

        return try await decodeResponse(
            data: data,
            httpResponse: httpResponse,
            diagnosticID: diagnosticID,
            endpointCategory: endpointCategory,
            startedAt: diagnosticStart
        )
    }

    private static func rateLimitError(
        data: Data,
        response: HTTPURLResponse,
        decoder: JSONDecoder
    ) -> APIError {
        let headerSeconds = response.value(forHTTPHeaderField: "Retry-After")
            .flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if let payload = try? decoder.decode(ErrorResponse.self, from: data) {
            return .rateLimited(RateLimitInfo(
                message: payload.message,
                retryAfterSeconds: headerSeconds ?? payload.retryAfterSeconds
            ))
        }
        if let envelope = try? decoder.decode(APIErrorEnvelope.self, from: data) {
            return .rateLimited(RateLimitInfo(
                message: envelope.message ?? "操作过于频繁。",
                retryAfterSeconds: headerSeconds ?? envelope.retryAfterSeconds
            ))
        }
        return .rateLimited(RateLimitInfo(
            message: "操作过于频繁。",
            retryAfterSeconds: headerSeconds
        ))
    }

    private func recordDiagnostic(
        id: String,
        endpointCategory: String,
        statusCode: Int?,
        startedAt: Date,
        stage: NetworkDiagnosticStage
    ) async {
        await NetworkDiagnosticRecorder.shared.record(NetworkDiagnosticEvent(
            requestID: id,
            endpointCategory: endpointCategory,
            statusCode: statusCode,
            durationMilliseconds: max(0, Int(Date().timeIntervalSince(startedAt) * 1_000)),
            stage: stage
        ))
    }

    private static func endpointCategory(for path: String) -> String {
        let segments = path.split(separator: "/").map { segment -> String in
            segment.allSatisfy(\.isNumber) ? "{id}" : String(segment)
        }
        return "/" + segments.joined(separator: "/")
    }
}

// 放在 extension 里：类体已贴着 swiftlint `type_body_length` 250 行的线。
extension URLSessionAPIClient {
    /// 按状态码分类响应，`request` 与 `upload` 共用（#848 D6）。
    /// 2xx 解码（信封优先、裸解兜底，策略本体在 `APIPayloadDecoder`），解码失败留一条诊断记录；
    /// 401 只抛 `.unauthorized`；429 走 `rateLimitError`；其余先按字符串 code 的错误体解，再按宽松信封解。
    private func decodeResponse<T: Decodable>(
        data: Data,
        httpResponse: HTTPURLResponse,
        diagnosticID: String,
        endpointCategory: String,
        startedAt diagnosticStart: Date
    ) async throws -> T {
        switch httpResponse.statusCode {
        case 200...299:
            if T.self == EmptyResponse.self, data.isEmpty {
                return EmptyResponse() as! T
            }
            do {
                return try APIPayloadDecoder.decodePayload(T.self, from: data, decoder: decoder)
            } catch {
                await recordDiagnostic(
                    id: diagnosticID,
                    endpointCategory: endpointCategory,
                    statusCode: httpResponse.statusCode,
                    startedAt: diagnosticStart,
                    stage: .decodingFailure
                )
                throw APIError.decodingError(error)
            }
        case 401:
            throw APIError.unauthorized
        case 429:
            throw Self.rateLimitError(data: data, response: httpResponse, decoder: decoder)
        default:
            // Try string-code ErrorResponse (e.g. {"code": "INVALID_VERIFICATION_CODE", "message": "..."})
            if let errorResponse = try? decoder.decode(ErrorResponse.self, from: data) {
                throw APIError.serverError(errorResponse)
            }
            // Accept the cloud backend's flexible error payload during contract convergence.
            if let envelope = try? decoder.decode(APIErrorEnvelope.self, from: data),
               let errorResponse = envelope.resolvedErrorResponse(statusCode: httpResponse.statusCode) {
                throw APIError.serverError(errorResponse)
            }
            throw APIError.unknown(statusCode: httpResponse.statusCode)
        }
    }
}
