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
}
