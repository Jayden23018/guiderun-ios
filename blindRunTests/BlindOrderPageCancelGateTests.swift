import XCTest
@testable import blindRun

/// 盲人订单页的取消守卫（`BlindOrderStatusViewModel.cancelOrder`）。首页那条路径见 `BlindArrivalCancelTests`。
@MainActor
final class BlindOrderPageCancelGateTests: XCTestCase {

    private static let tooEarlyMessage = "陪跑员刚到不久，请先打电话联系对方；若一直没碰上，10月10日 10:10之后可以取消"

    private static func arrivedOrder(cancelOpensIn offset: TimeInterval) -> OrderDetailResponse {
        var order = OrderDetailResponse.preview(orderId: 58, status: .driverArrived)
        order.earliestBlindCancelAt = DateFormatter.aidRunBackendLocalDateTime.string(from: Date().addingTimeInterval(offset))
        return order
    }

    /// 首页在置灰时本地拦下（上面那条）；订单页在置灰时照发，由后端 409 把时刻念出来。
    /// 订单页那一行置灰不可按，正常走不到这里；走到了说明本机时钟比后端快，这时信后端。
    /// 别把两条路径统一成本地拦：时钟有偏差时，到点了也取消不了。
    func testOrderPageSendsALockedArrivalCancelAndReadsTheServerTime() async {
        let service = FakeOrderService()
        service.orderDetailResult = .success(Self.arrivedOrder(cancelOpensIn: 600))
        service.cancelResult = .failure(APIError.serverError(ErrorResponse(code: "BLIND_CANCEL_TOO_EARLY", message: Self.tooEarlyMessage)))
        let appState = AppState(safety: FakeSafetyService(), orders: service)
        appState.currentEnvironment = .mock
        let viewModel = BlindOrderStatusViewModel()
        viewModel.configure(appState: appState, speechService: SpeechService())
        await viewModel.loadOrder(orderId: 58, speakChanges: false)
        XCTAssertEqual(viewModel.order?.status, .driverArrived, "前提：订单页拿到了汇合态的单")

        await viewModel.cancelOrder()

        XCTAssertEqual(service.callCount("cancel(orderId:)"), 1, "置灰时订单页没有照发")
        XCTAssertEqual(viewModel.errorMessage, Self.tooEarlyMessage)
    }

    /// 不在可取消的状态、也不在汇合态：订单页本地拦下，不发请求。
    func testOrderPageBlocksCancelOutsideTheCancellableStates() async {
        let service = FakeOrderService()
        service.orderDetailResult = .success(.preview(orderId: 58, status: .inProgress))
        let appState = AppState(safety: FakeSafetyService(), orders: service)
        appState.currentEnvironment = .mock
        let viewModel = BlindOrderStatusViewModel()
        viewModel.configure(appState: appState, speechService: SpeechService())
        await viewModel.loadOrder(orderId: 58, speakChanges: false)
        XCTAssertEqual(viewModel.order?.status, .inProgress, "前提")

        await viewModel.cancelOrder()

        XCTAssertEqual(service.callCount("cancel(orderId:)"), 0)
        XCTAssertEqual(viewModel.errorMessage, "现在不能取消这个订单。")
    }
}
