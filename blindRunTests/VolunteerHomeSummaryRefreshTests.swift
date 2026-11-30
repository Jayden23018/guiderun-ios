import XCTest
import AMapSearchKit
import AVFAudio
import CoreLocation
import SwiftUI
@testable import blindRun

@MainActor
final class VolunteerHomeSummaryRefreshTests: XCTestCase, BlindRunTestSupport {
    func testVolunteerHomeRefreshesBackendAuthoritativeDispatchSummary() async {
        let client = Self.makeDispatchSummaryService(
            first: .success(Self.dispatchSummaryUnavailable),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        let viewModel = VolunteerHomeViewModel()
        viewModel.configure(with: appState, speechService: SpeechService())

        await viewModel.refreshDispatchSummary()
        XCTAssertFalse(viewModel.dispatchSummary?.canDispatch ?? true)
        XCTAssertEqual(viewModel.statusText, "服务端未返回不可接单原因")

        await viewModel.refreshDispatchSummary()
        XCTAssertTrue(viewModel.dispatchSummary?.canDispatch ?? false)
        XCTAssertEqual(viewModel.statusText, VolunteerDispatchSummaryResponse.onlineWaitingText)
        XCTAssertEqual(client.callCount("dispatchSummary()"), 2)
    }

    func testVolunteerHomeSummaryRefreshPreservesActionError() async {
        let client = Self.makeDispatchSummaryService(
            first: .success(Self.dispatchSummaryUnavailable),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        let viewModel = VolunteerHomeViewModel()
        viewModel.configure(with: appState, speechService: SpeechService())
        viewModel.errorMessage = "可服务状态更新失败，请重试"

        await viewModel.refreshDispatchSummary()

        XCTAssertEqual(viewModel.errorMessage, "可服务状态更新失败，请重试")
        XCTAssertNil(viewModel.dispatchSummaryErrorMessage)
        XCTAssertEqual(viewModel.displayedErrorMessage, "可服务状态更新失败，请重试")
    }

    func testVolunteerHomeSummaryRefreshErrorRecoversIndependently() async {
        let client = Self.makeDispatchSummaryService(
            first: .failure(APIError.serverError(
                ErrorResponse(code: "DISPATCH_SUMMARY_UNAVAILABLE", message: "派单摘要暂时不可用")
            )),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        let viewModel = VolunteerHomeViewModel()
        viewModel.configure(with: appState, speechService: SpeechService())

        await viewModel.refreshDispatchSummary()
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.dispatchSummaryErrorMessage, "派单摘要暂时不可用")
        XCTAssertEqual(viewModel.displayedErrorMessage, "派单摘要暂时不可用")

        await viewModel.refreshDispatchSummary()
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.dispatchSummaryErrorMessage)
        XCTAssertTrue(viewModel.dispatchSummary?.canDispatch ?? false)
    }

    func testVolunteerReconnectImmediatelyReportsLatestLocationAndRefreshesSummary() async {
        let client = Self.makeDispatchSummaryService(
            first: .success(Self.dispatchSummaryUnavailable),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        appState.currentEnvironment = .demoCloud
        appState.activeRole = .volunteer
        let service = WebSocketService()
        appState.webSocketService = service
        var reportCount = 0
        let expectedLocation = CLLocationCoordinate2D(latitude: 39.905, longitude: 116.408)
        let viewModel = VolunteerHomeViewModel(
            dispatchPropagationDelay: 0,
            reportVolunteerLocation: { _, location, authorized in
                XCTAssertTrue(authorized)
                XCTAssertEqual(location?.latitude, expectedLocation.latitude)
                XCTAssertEqual(location?.longitude, expectedLocation.longitude)
                reportCount += 1
                return true
            }
        )
        viewModel.configure(
            with: appState,
            speechService: SpeechService(),
            currentLocationProvider: { expectedLocation },
            locationAuthorizedProvider: { true }
        )
        // #368：为派单上报位置的前提是开着接单开关、且本机有志愿者位置轨迹同意。
        appState.recordLocationTrackConsent(.volunteerLocationTrack)
        viewModel.isAvailable = true
        viewModel.setSceneActive(true)

        service.simulateConnectionStateForTesting(.connected)
        service.simulateConnectionStateForTesting(.reconnecting(attempt: 1))
        service.simulateConnectionStateForTesting(.connected)

        let didRecover = await waitUntil {
            reportCount == 1 && client.callCount("dispatchSummary()") == 1
        }
        XCTAssertTrue(didRecover)
        XCTAssertNil(viewModel.locationDispatchWarning)
    }

    /// 生产代码里的连续失败阈值（VolunteerHomeViewModel.locationReportFailureThreshold）。
    private static let locationReportFailureThreshold = 3

    /// 单次采样为 nil 是常见瞬态，必须完全静默：横幅不能闪，也不能播报。
    func testVolunteerSingleLocationReportFailureStaysSilent() async {
        let client = Self.makeDispatchSummaryService(
            first: .success(Self.dispatchSummaryUnavailable),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        appState.currentEnvironment = .demoCloud
        let speechService = SpeechService()
        let viewModel = VolunteerHomeViewModel(
            dispatchPropagationDelay: 0,
            reportVolunteerLocation: { _, _, _ in false }
        )
        viewModel.configure(with: appState, speechService: speechService)
        // #368：为派单上报位置的前提是开着接单开关、且本机有志愿者位置轨迹同意。
        appState.recordLocationTrackConsent(.volunteerLocationTrack)
        viewModel.isAvailable = true

        await viewModel.reportLocationThenRefreshSummary(
            currentLocation: nil,
            locationAuthorized: false
        )

        XCTAssertNil(viewModel.locationDispatchWarning)
        XCTAssertNil(speechService.lastSpokenText)
    }

    /// 连续失败达到阈值才报警，且重复失败不重复播报。
    func testVolunteerMissingLocationShowsAndSpeaksDispatchWarningAfterThreshold() async {
        let client = Self.makeDispatchSummaryService(
            first: .success(Self.dispatchSummaryUnavailable),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        appState.currentEnvironment = .demoCloud
        let speechService = SpeechService()
        let viewModel = VolunteerHomeViewModel(
            dispatchPropagationDelay: 0,
            reportVolunteerLocation: { _, _, _ in false }
        )
        viewModel.configure(with: appState, speechService: speechService)
        // #368：为派单上报位置的前提是开着接单开关、且本机有志愿者位置轨迹同意。
        appState.recordLocationTrackConsent(.volunteerLocationTrack)
        viewModel.isAvailable = true

        for attempt in 1..<Self.locationReportFailureThreshold {
            await viewModel.reportLocationThenRefreshSummary(
                currentLocation: nil,
                locationAuthorized: false
            )
            XCTAssertNil(viewModel.locationDispatchWarning, "第 \(attempt) 次失败仍应静默")
        }

        await viewModel.reportLocationThenRefreshSummary(
            currentLocation: nil,
            locationAuthorized: false
        )
        XCTAssertEqual(viewModel.locationDispatchWarning, "定位暂不可用，可能无法收到派单")
        XCTAssertEqual(speechService.lastSpokenText, "定位暂不可用，可能无法收到派单")

        // 已在报警状态时再失败，不得重复播报。
        speechService.speak("哨兵播报")
        await viewModel.reportLocationThenRefreshSummary(
            currentLocation: nil,
            locationAuthorized: false
        )
        XCTAssertEqual(viewModel.locationDispatchWarning, "定位暂不可用，可能无法收到派单")
        XCTAssertEqual(speechService.lastSpokenText, "哨兵播报")
    }

    /// 中途上报成功要清空横幅并复位计数，之后再来一次瞬态失败仍然不报警。
    func testVolunteerSuccessfulLocationReportResetsWarningSuppression() async {
        let client = Self.makeDispatchSummaryService(
            first: .success(Self.dispatchSummaryUnavailable),
            rest: Self.dispatchSummaryAvailable
        )
        let appState = AppState(orders: client)
        appState.currentEnvironment = .demoCloud
        let speechService = SpeechService()
        var shouldSucceed = false
        let viewModel = VolunteerHomeViewModel(
            dispatchPropagationDelay: 0,
            reportVolunteerLocation: { _, _, _ in shouldSucceed }
        )
        viewModel.configure(with: appState, speechService: speechService)
        // #368：为派单上报位置的前提是开着接单开关、且本机有志愿者位置轨迹同意。
        appState.recordLocationTrackConsent(.volunteerLocationTrack)
        viewModel.isAvailable = true

        for _ in 0..<Self.locationReportFailureThreshold {
            await viewModel.reportLocationThenRefreshSummary(
                currentLocation: nil,
                locationAuthorized: false
            )
        }
        XCTAssertEqual(viewModel.locationDispatchWarning, "定位暂不可用，可能无法收到派单")

        shouldSucceed = true
        await viewModel.reportLocationThenRefreshSummary(
            currentLocation: CLLocationCoordinate2D(latitude: 39.905, longitude: 116.408),
            locationAuthorized: true
        )
        XCTAssertNil(viewModel.locationDispatchWarning)

        speechService.speak("哨兵播报")
        shouldSucceed = false
        await viewModel.reportLocationThenRefreshSummary(
            currentLocation: nil,
            locationAuthorized: false
        )
        XCTAssertNil(viewModel.locationDispatchWarning, "复位后单次失败必须重新回到静默")
        XCTAssertEqual(speechService.lastSpokenText, "哨兵播报")
    }

    // MARK: - 刷新状态由两路合成（#862）

    /// 摘要刷新先开始、整页刷新后开始、摘要先结束：整页那次还在跑，「刷新中」不许提前消失。
    /// 旧写法两路共用一份状态，摘要那次收尾写 `.idle`，这条第二个断言会红。
    func testSummaryRefreshFinishingFirstKeepsThePageRefreshIndicator() async {
        let viewModel = VolunteerHomeViewModel()
        let pageGate = RefreshGate()
        let summaryGate = RefreshGate()

        let summary = Task { await viewModel.summaryRefresh.run { _ in } work: { _ in await summaryGate.wait() } }
        await Self.yieldUntil { summaryGate.waiterCount == 1 }
        let page = Task { await viewModel.pageRefresh.run { _ in } work: { _ in await pageGate.wait() } }
        await Self.yieldUntil { pageGate.waiterCount == 1 }
        XCTAssertTrue(viewModel.isLoading)

        summaryGate.open()
        let summaryOutcome = await summary.value
        XCTAssertEqual(summaryOutcome, .finished)
        XCTAssertTrue(viewModel.isLoading, "整页刷新还在跑，摘要刷新收尾把「刷新中」清掉了")
        XCTAssertTrue(viewModel.refreshPhase.isRefreshing)

        pageGate.open()
        let pageOutcome = await page.value
        XCTAssertEqual(pageOutcome, .finished)
        XCTAssertFalse(viewModel.isLoading, "两路都结束了，应当回到空闲")
        XCTAssertEqual(viewModel.refreshPhase, .idle)
    }

    /// 反过来：整页先结束、摘要还在跑，同样要保持「刷新中」，直到摘要也结束。
    func testPageRefreshFinishingFirstKeepsTheSummaryRefreshIndicator() async {
        let viewModel = VolunteerHomeViewModel()
        let pageGate = RefreshGate()
        let summaryGate = RefreshGate()

        let page = Task { await viewModel.pageRefresh.run { _ in } work: { _ in await pageGate.wait() } }
        await Self.yieldUntil { pageGate.waiterCount == 1 }
        let summary = Task { await viewModel.summaryRefresh.run { _ in } work: { _ in await summaryGate.wait() } }
        await Self.yieldUntil { summaryGate.waiterCount == 1 }

        pageGate.open()
        _ = await page.value
        XCTAssertTrue(viewModel.isLoading, "摘要刷新还在跑，整页刷新收尾把「刷新中」清掉了")

        summaryGate.open()
        _ = await summary.value
        XCTAssertFalse(viewModel.isLoading)
    }

    /// 让出主线程直到条件成立，最多 2 秒（同 `SingleFlightRefreshTests`）。
    private static func yieldUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            await Task.yield()
        }
    }

    private static var dispatchSummaryUnavailable: VolunteerDispatchSummaryResponse {
        decodeDispatchSummary(#"{"canDispatch":false,"notAvailableReasons":[],"wantsDispatch":true}"#)
    }
}

/// 一道手动开的闸：`wait()` 挂起，`open()` 一次放行所有人（同 `SingleFlightRefreshTests.Gate`，那份是 private）。
@MainActor
private final class RefreshGate {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    var waiterCount: Int { continuations.count }

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuations.append($0) }
    }

    func open() {
        isOpen = true
        let pending = continuations
        continuations.removeAll()
        pending.forEach { $0.resume() }
    }
}
