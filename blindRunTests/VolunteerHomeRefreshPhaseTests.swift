import XCTest
@testable import blindRun

/// 陪跑员首页的刷新状态由整页、派单摘要两路合成（#862）。
///
/// 两路各是一个 `SingleFlightRefresh`。旧写法两路共用一份 `refreshPhase`，后写的覆盖先写的：
/// 一路收尾（正常结束或被取消）写 `.idle`，另一路还在跑，「刷新中」却没了。
/// 每条用例都让两路重叠，再在「共用一份状态」会写错的那一刻断言。
@MainActor
final class VolunteerHomeRefreshPhaseTests: XCTestCase {

    /// 摘要刷新先开始、整页刷新后开始、摘要先结束：整页那次还在跑，「刷新中」不许提前消失。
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

    /// 整页那一路被 `cancel()` 停掉（`unload` 走的就是这条）时，摘要那一路还在跑：仍是「刷新中」。
    /// `cancel()` 会同步写 `.idle`，共用一份状态的话这一刻就清掉了。
    func testCancellingThePageRefreshKeepsTheSummaryRefreshIndicator() async {
        let viewModel = VolunteerHomeViewModel()
        let pageGate = RefreshGate()
        let summaryGate = RefreshGate()

        let summary = Task { await viewModel.summaryRefresh.run { _ in } work: { _ in await summaryGate.wait() } }
        await Self.yieldUntil { summaryGate.waiterCount == 1 }
        let page = Task { await viewModel.pageRefresh.run { _ in } work: { _ in await pageGate.wait() } }
        await Self.yieldUntil { pageGate.waiterCount == 1 }

        viewModel.pageRefresh.cancel()
        XCTAssertFalse(viewModel.pageRefresh.isRunning)
        XCTAssertTrue(viewModel.isLoading, "整页刷新被取消，摘要刷新还在跑，「刷新中」被清掉了")

        pageGate.open()
        let pageOutcome = await page.value
        XCTAssertEqual(pageOutcome, .cancelled)
        XCTAssertTrue(viewModel.isLoading, "被取消的整页刷新收尾时又把「刷新中」清掉了")

        summaryGate.open()
        _ = await summary.value
        XCTAssertFalse(viewModel.isLoading)
    }

    /// 发起摘要刷新的那个 Task 被取消，整页那一路还在跑：仍是「刷新中」。
    /// 摘要的 `work` 用可取消的等待，取消后它自己返回，那一路照常收尾写 `.idle`。
    func testCancellingTheSummaryTaskKeepsThePageRefreshIndicator() async {
        let viewModel = VolunteerHomeViewModel()
        let pageGate = RefreshGate()
        let box = PhaseBox()

        let page = Task { await viewModel.pageRefresh.run { _ in } work: { _ in await pageGate.wait() } }
        await Self.yieldUntil { pageGate.waiterCount == 1 }
        let summary = Task {
            await viewModel.summaryRefresh.run { _ in } work: { _ in
                box.summaryWorkStarted = true
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
        await Self.yieldUntil { box.summaryWorkStarted }

        summary.cancel()
        let summaryOutcome = await summary.value
        XCTAssertEqual(summaryOutcome, .cancelled)
        XCTAssertFalse(viewModel.summaryRefresh.isRunning)
        XCTAssertTrue(viewModel.isLoading, "摘要刷新被取消，整页刷新还在跑，「刷新中」被清掉了")

        pageGate.open()
        _ = await page.value
        XCTAssertFalse(viewModel.isLoading)
    }

    /// 两路同时在刷新时，`refreshPhase` 报整页那一次（它覆盖的内容更多）。
    ///
    /// 整页先开始、摘要后开始：共用一份状态时后写的是摘要那份，返回摘要那份的实现也是它 ——
    /// 两种错误实现在这里都会得到摘要的请求号。
    func testOverlappingRefreshesReportThePageRequest() async throws {
        let viewModel = VolunteerHomeViewModel()
        let pageGate = RefreshGate()
        let summaryGate = RefreshGate()
        let box = PhaseBox()

        let page = Task {
            await viewModel.pageRefresh.run { ticket in box.pageRequestID = ticket.id } work: { _ in await pageGate.wait() }
        }
        await Self.yieldUntil { pageGate.waiterCount == 1 }
        let summary = Task {
            await viewModel.summaryRefresh.run { ticket in box.summaryRequestID = ticket.id } work: { _ in await summaryGate.wait() }
        }
        await Self.yieldUntil { summaryGate.waiterCount == 1 }

        let pageID = try XCTUnwrap(box.pageRequestID)
        let summaryID = try XCTUnwrap(box.summaryRequestID)
        XCTAssertNotEqual(pageID, summaryID)
        XCTAssertEqual(viewModel.refreshPhase, .refreshing(requestID: pageID), "两路都在跑时应当报整页那一次")
        XCTAssertNotEqual(viewModel.refreshPhase, .refreshing(requestID: summaryID))

        // 整页结束后，剩下的摘要那一路接着报自己的请求号。
        pageGate.open()
        _ = await page.value
        XCTAssertEqual(viewModel.refreshPhase, .refreshing(requestID: summaryID))

        summaryGate.open()
        _ = await summary.value
        XCTAssertEqual(viewModel.refreshPhase, .idle)
    }

    // MARK: - 辅助

    /// 让出主线程直到条件成立，最多 2 秒（同 `SingleFlightRefreshTests`）。
    private static func yieldUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            await Task.yield()
        }
    }
}

/// 闭包里要写的标志与请求号放这里，避免在并发闭包里改捕获的局部变量。
@MainActor
private final class PhaseBox {
    var summaryWorkStarted = false
    var pageRequestID: UUID?
    var summaryRequestID: UUID?
}

/// 一道手动开的闸：`wait()` 挂起，`open()` 一次放行所有人。不响应取消
/// （同 `SingleFlightRefreshTests.Gate`，那份是 private）。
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
