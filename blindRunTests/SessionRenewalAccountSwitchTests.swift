import XCTest
@testable import blindRun

/// #875：续期回来之后换了账号，旧请求的重试不许发出、重试的 401 不许按会话结束处理。
///
/// `SessionAwareAPIClient` 会把 `.unauthorized` 交给 `handleAuthenticatedAPIError`，
/// 而这时被踢掉的是新登录的账号 B。正常的续期重试见 `SessionRenewalTests`。
@MainActor
final class SessionRenewalAccountSwitchTests: XCTestCase {

    override func tearDown() {
        RenewalStubURLProtocol.reset()
        super.tearDown()
    }

    /// #875：续期回来之后、重试发出之前换了账号。旧请求不许再发重试，也不许按 401 抛 ——
    /// `SessionAwareAPIClient` 会把 `.unauthorized` 交给 `handleAuthenticatedAPIError`，踢掉的是账号 B。
    func testAccountSwitchAfterRenewalButBeforeTheRetryDropsTheRetry() async {
        let harness = RefresherHarness(access: "access-A", refresh: "refresh-A")
        harness.exchangeResult = .success(SessionRenewalTests.renewal(access: "access-A2", refresh: "refresh-A2"))
        RenewalStubURLProtocol.responder = { _ in (401, "") }
        let refresher: SessionTokenRefresher = harness.refresher
        // 续期器在返回 `.renewed` 之前同步回调这里：此刻登录 B，正好落在「续期回来、重试未发」之间。
        refresher.onAccessTokenRenewed = { [unowned refresher, unowned harness] _ in
            refresher.storeCredential(from: SessionRenewalTests.renewal(access: "access-B", refresh: "refresh-B"))
            harness.accessStore.save("access-B")
        }
        let client = SessionRenewalTests.client(harness: harness)

        do {
            let _: ApiSuccessResponse = try await client.get("/api/orders/42")
            XCTFail("旧请求应当失败")
        } catch APIError.networkError(let underlying) {
            XCTAssertTrue(underlying is CancellationError, "按「属于上一次登录」失败，实际 \(underlying)")
        } catch {
            XCTFail("不许按 401 或别的错误抛（401 会把新登录的账号 B 踢掉），实际 \(error)")
        }
        XCTAssertEqual(
            RenewalStubURLProtocol.authorizationHeaders,
            ["Bearer access-A"],
            "换了账号之后旧请求不再重试"
        )
    }

    /// #875：重试已经在路上时换了账号，重试回来的 401 属于上一次登录，同样不许按 401 抛。
    func testUnauthorizedRetryAfterAnAccountSwitchIsNotTreatedAsSessionEnd() async {
        let harness = RefresherHarness(access: "access-A", refresh: "refresh-A")
        harness.exchangeResult = .success(SessionRenewalTests.renewal(access: "access-A2", refresh: "refresh-A2"))
        let retryMayAnswer = DispatchSemaphore(value: 0)
        RenewalStubURLProtocol.responder = { request in
            // 重试那条先压住，等测试把账号换成 B 再回 401。
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer access-A2" {
                retryMayAnswer.wait()
            }
            return (401, "")
        }
        let client = SessionRenewalTests.client(harness: harness)

        let pending = Task { () -> ApiSuccessResponse in try await client.get("/api/orders/42") }
        for _ in 0..<200 where RenewalStubURLProtocol.authorizationHeaders.count < 2 {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(RenewalStubURLProtocol.authorizationHeaders, ["Bearer access-A", "Bearer access-A2"], "重试已经发出")
        harness.refresher.storeCredential(from: SessionRenewalTests.renewal(access: "access-B", refresh: "refresh-B"))
        harness.accessStore.save("access-B")
        retryMayAnswer.signal()
        let result = await pending.result

        switch result {
        case .success:
            XCTFail("旧请求应当失败")
        case .failure(APIError.networkError(let underlying)):
            XCTAssertTrue(underlying is CancellationError, "按「属于上一次登录」失败，实际 \(underlying)")
        case .failure(let error):
            XCTFail("不许按 401 或别的错误抛（401 会把新登录的账号 B 踢掉），实际 \(error)")
        }
        XCTAssertEqual(harness.sentRefreshTokens, ["refresh-A"], "不为旧请求再续期")
    }

    /// #875：第一次请求就成功，但它在路上时换了账号。A 的数据不许交回去（可能被写进 B 的界面状态）。
    func testSuccessfulResponseAfterAnAccountSwitchIsNotHandedBack() async {
        let harness = RefresherHarness(access: "access-A", refresh: "refresh-A")
        let responseMayArrive = DispatchSemaphore(value: 0)
        RenewalStubURLProtocol.responder = { _ in
            responseMayArrive.wait()
            return (200, #"{"success":true,"data":{"success":true}}"#)
        }
        let client = SessionRenewalTests.client(harness: harness)

        let pending = Task { () -> ApiSuccessResponse in try await client.get("/api/orders/42") }
        for _ in 0..<200 where RenewalStubURLProtocol.authorizationHeaders.isEmpty {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(RenewalStubURLProtocol.authorizationHeaders, ["Bearer access-A"], "请求已经发出")
        harness.refresher.storeCredential(from: SessionRenewalTests.renewal(access: "access-B", refresh: "refresh-B"))
        harness.accessStore.save("access-B")
        responseMayArrive.signal()

        Self.assertBelongsToPreviousLogin(await pending.result)
    }

    /// #875：续期判「登录已结束」（`.invalid`）回来时已经换了账号，不许按 401 抛 —— 那会把 B 踢掉。
    ///
    /// 换账号落在续期器删掉 A 的 refresh 那一刻：它已经比过登录代号，正要返回 `.invalid`。
    func testInvalidRenewalAfterAnAccountSwitchIsNotTreatedAsSessionEnd() async {
        let fixture = SwitchingRefresherFixture()
        fixture.refresher.exchange = { _ in throw APIError.unauthorized }
        fixture.refreshStorage.onDelete = { [unowned fixture] in fixture.switchToAccountB() }
        RenewalStubURLProtocol.responder = { _ in (401, "") }

        let result = await Self.fetch(with: fixture.client())

        Self.assertBelongsToPreviousLogin(result)
        XCTAssertEqual(RenewalStubURLProtocol.authorizationHeaders, ["Bearer access-A"], "登录已结束，不重试")
    }

    /// #875：续期暂时不可用（503）回来时已经换了账号，同样按「属于上一次登录」处理，不交回 503。
    func testUnavailableRenewalAfterAnAccountSwitchBelongsToThePreviousLogin() async {
        let fixture = SwitchingRefresherFixture()
        // 续期器在 503 之后算冷却时会读一次时钟：此刻它已比过登录代号，正要返回 `.unavailable`。
        fixture.refresher.exchange = { [unowned fixture] _ in
            fixture.switchOnNextClockRead = true
            throw APIError.unknown(statusCode: 503)
        }
        RenewalStubURLProtocol.responder = { _ in (401, "") }

        let result = await Self.fetch(with: fixture.client())

        Self.assertBelongsToPreviousLogin(result)
    }

    // MARK: - Helpers

    private static func fetch(with client: URLSessionAPIClient) async -> Result<ApiSuccessResponse, Error> {
        do {
            let response: ApiSuccessResponse = try await client.get("/api/orders/42")
            return .success(response)
        } catch {
            return .failure(error)
        }
    }

    private static func assertBelongsToPreviousLogin(
        _ result: Result<ApiSuccessResponse, Error>,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch result {
        case .success:
            XCTFail("A 的请求在换账号之后不许交回结果", file: file, line: line)
        case .failure(APIError.networkError(let underlying)):
            XCTAssertTrue(underlying is CancellationError, "按「属于上一次登录」失败，实际 \(underlying)", file: file, line: line)
        case .failure(let error):
            XCTFail("不许按 401 或别的错误抛（401 会把新登录的账号 B 踢掉），实际 \(error)", file: file, line: line)
        }
    }
}

/// 能在续期器内部某一刻插进「登录 B」的续期器装配。`RefresherHarness` 的存储与时钟不可插桩，所以另起一个。
@MainActor
final class SwitchingRefresherFixture {
    let accessStore = InMemoryTokenStore(token: "access-A")
    let refreshStorage = HookedTokenStore()
    var switchOnNextClockRead = false
    private(set) var refresher: SessionTokenRefresher!

    init() {
        let credentialStore = RefreshCredentialStore(storage: refreshStorage)
        credentialStore.save(RefreshCredential(refreshToken: "refresh-A", issuedAt: Date(), expiresIn: 3600))
        refresher = SessionTokenRefresher(accessStore: accessStore, credentialStore: credentialStore, now: { [unowned self] in
            if self.switchOnNextClockRead {
                self.switchOnNextClockRead = false
                self.switchToAccountB()
            }
            return Date()
        })
    }

    func switchToAccountB() {
        refresher.storeCredential(from: SessionRenewalTests.renewal(access: "access-B", refresh: "refresh-B"))
        accessStore.save("access-B")
    }

    func client() -> URLSessionAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RenewalStubURLProtocol.self]
        let accessStore = accessStore
        return URLSessionAPIClient(
            baseURL: URL(string: "https://renewal.test")!,
            session: URLSession(configuration: configuration),
            tokenProvider: { accessStore.read() },
            sessionRenewer: refresher
        )
    }
}

/// `delete()` 时跑一次钩子的存储。只跑一次：钩子里再存再删不会递归。
final class HookedTokenStore: TokenStoring {
    private var token: String?
    var onDelete: (() -> Void)?

    func save(_ token: String) { self.token = token }
    func read() -> String? { token }
    func delete() {
        token = nil
        let hook = onDelete
        onDelete = nil
        hook?()
    }
}
