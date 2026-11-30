import Foundation
@testable import blindRun

/// `OrderServing` 的测试替身。形状照 `FakeAuthService`。
///
/// 硬规矩两条，违反了就等于把 `MockAPIClient` 的病搬到新层：
/// 1. **不许含任何业务判定**（校验 / 状态机 / 按参数选返回值）。
///    每个方法只做两件事：记一笔调用、返回注入的罐装值。
/// 2. **默认是失败而不是成功**：没打桩的方法抛 `NotStubbed`，
///    用例因此会明确地红在「你没打这个桩」上，而不是拿到一个凭空捏造的成功值继续跑。
///
/// 比 `FakeAuthService` 多两样东西，两样都不是业务判定：
/// - **队列**（`orderDetailResults` 等）：一串按顺序弹出的罐装值，用来演「第一次和第二次
///   后端回的不一样」。队列空了就退回单值 `xxxResult`，**不看任何入参**。
/// - **闸门**（`orderDetailGate`）：一个可以把调用挂住的 async 钩子，用来演「确认请求还没回来」。
///   它替掉的是 `TransitionConfirmationAPIClient` 里那套 `UnsafeContinuation`。
final class FakeOrderService: OrderServing, @unchecked Sendable {

    struct NotStubbed: Error, CustomStringConvertible {
        let method: String
        var description: String { "FakeOrderService.\(method) 没有打桩" }
    }

    /// 调用顺序，元素是 `#function`（如 `"cancel(orderId:)"`）。
    private(set) var calls: [String] = []

    /// 每个方法各自的调用次数。断言「被打了几次」用。
    private(set) var callCounts: [String: Int] = [:]

    func callCount(_ method: String) -> Int { callCounts[method] ?? 0 }

    // MARK: 罐装返回值

    var createOrderResult: Result<OrderResponse, Error> = .failure(NotStubbed(method: "createOrder"))
    var myOrdersResult: Result<PagedOrderResponse, Error> = .failure(NotStubbed(method: "myOrders"))
    var activeOrderResult: Result<ActiveOrderEnvelope, Error> = .failure(NotStubbed(method: "activeOrder"))
    /// 默认给**空页**而不是 `NotStubbed`：志愿者首页每次加载都会拉一次预约单，
    /// 让既有的一批首页用例全部为它补一行打桩是纯噪音，而「没有预约单」是最常见的真实情况。
    var scheduledOrdersResult: Result<PagedOrderResponse, Error> = .success(
        PagedOrderResponse(
            content: [], totalElements: 0, totalPages: 0,
            number: 0, size: 20, first: true, last: true, empty: true
        )
    )
    /// `status=PENDING_ACCEPT` 那一次调用的返回。与上面那条**分开打桩**，理由见
    /// `volunteerOrders(status:)`：共用一个桩会让「漏拉一条」变得无法断言。
    var pendingAcceptOrdersResult: Result<PagedOrderResponse, Error> = .success(
        PagedOrderResponse(
            content: [], totalElements: 0, totalPages: 0,
            number: 0, size: 20, first: true, last: true, empty: true
        )
    )
    /// 按调用顺序记下每一次问的是哪个状态 —— 「两条都发了」这件事只能这么断言。
    var lastVolunteerOrdersStatuses: [RunOrderStatus] = []
    var orderDetailResult: Result<OrderDetailResponse, Error> = .failure(NotStubbed(method: "orderDetail"))
    /// 默认给**空数组**而不是 `NotStubbed`，理由同 `scheduledOrdersResult`：
    /// 每收到一条邀请都会拉一次，让既有的一批派单用例各补一行打桩是纯噪音，
    /// 而「补不到」本来就是这条路径的合法降级（志愿者没上报位置 / 资质未审核都返空数组）。
    var availableOrdersResult: Result<[AvailableOrderResponse], Error> = .success([])
    var pendingInvitesResult: Result<PendingInvitesResponse, Error> = .failure(NotStubbed(method: "pendingInvites"))
    var lastCancelReason: OrderCancelReason?
    var cancelResult: Result<CancelOrderResponse, Error> = .failure(NotStubbed(method: "cancel"))
    var respondResult: Result<Void, Error> = .failure(NotStubbed(method: "respond"))
    var enRouteResult: Result<Void, Error> = .failure(NotStubbed(method: "enRoute"))
    var arrivedResult: Result<Void, Error> = .failure(NotStubbed(method: "arrived"))
    /// 让「已到达」的请求在路上停一会儿：测「请求在路上时这一单被转走」（#456）。
    var arrivedDelayNanoseconds: UInt64 = 0
    var startServiceResult: Result<Void, Error> = .failure(NotStubbed(method: "startService"))
    var finishResult: Result<FinishOrderResponse, Error> = .failure(NotStubbed(method: "finish"))
    var confirmSafeResult: Result<Void, Error> = .failure(NotStubbed(method: "confirmSafe"))
    var confirmDepartureResult: Result<Void, Error> = .failure(NotStubbed(method: "confirmDeparture"))
    var quickMessageResult: Result<OrderNudgeResponse, Error> = .failure(NotStubbed(method: "sendQuickMessage"))
    var ringRunnerResult: Result<OrderNudgeResponse, Error> = .failure(NotStubbed(method: "ringRunner"))
    var endWaitingResult: Result<Void, Error> = .failure(NotStubbed(method: "endWaiting"))
    var pauseRunResult: Result<Void, Error> = .failure(NotStubbed(method: "pauseRun"))
    var resumeRunResult: Result<Void, Error> = .failure(NotStubbed(method: "resumeRun"))
    var liveActivityTokenResult: Result<Void, Error> = .failure(NotStubbed(method: "registerLiveActivityToken"))
    var runnerMessageResult: Result<RunnerMessageResponse, Error> = .failure(NotStubbed(method: "updateRunnerMessage"))
    private(set) var lastRunnerMessageText: String?
    private(set) var lastQuickMessageCode: QuickMessageCode?
    var keepWaitingResult: Result<Void, Error> = .failure(NotStubbed(method: "keepWaiting"))
    var submitReviewResult: Result<Void, Error> = .failure(NotStubbed(method: "submitReview"))
    var reviewsResult: Result<OrderReviewEnvelope, Error> = .failure(NotStubbed(method: "reviews"))
    var statusLogsResult: Result<[OrderStatusLog], Error> = .failure(NotStubbed(method: "statusLogs"))
    var departureResult: Result<VolunteerDepartureResponse, Error> = .failure(NotStubbed(method: "departure"))
    var departuresResult: Result<PageVolunteerDepartureResponse, Error> = .failure(NotStubbed(method: "departures"))
    private(set) var lastDeparturesPage: Int?
    var introCallViewResult: Result<IntroCallView, Error> = .failure(NotStubbed(method: "introCallView"))
    var submitIntroCallDecisionResult: Result<Void, Error> = .failure(NotStubbed(method: "submitIntroCallDecision"))
    var notifyIntroCallIncomingResult: Result<Void, Error> = .failure(NotStubbed(method: "notifyIntroCallIncoming"))
    var confirmIntroCallPlanResult: Result<IntroCallPlanConfirmation, Error> = .failure(NotStubbed(method: "confirmIntroCallPlan"))
    private(set) var lastConfirmedPlanVersion: Int?
    var startLiveShareResult: Result<ShareLinkResponse, Error> = .failure(NotStubbed(method: "startLiveShare"))
    var stopLiveShareResult: Result<Void, Error> = .failure(NotStubbed(method: "stopLiveShare"))
    var volunteerLocationResult: Result<VolunteerLocationResponse, Error> = .failure(NotStubbed(method: "volunteerLocation"))
    var dispatchSummaryResult: Result<VolunteerDispatchSummaryResponse, Error> = .failure(NotStubbed(method: "dispatchSummary"))
    var setDispatchStatusResult: Result<Void, Error> = .failure(NotStubbed(method: "setDispatchStatus"))

    var nearby = NearbyStub()

    // MARK: 按顺序弹出的罐装值（空了退回上面的单值）

    var orderDetailResults: [Result<OrderDetailResponse, Error>] = []
    var dispatchSummaryResults: [Result<VolunteerDispatchSummaryResponse, Error>] = []

    /// 挂住 `orderDetail` 的钩子。设了就在返回罐装值之前 `await` 它一次。
    var orderDetailGate: (@Sendable () async -> Void)?

    // MARK: 最后一次收到的参数（断言「传下去的是哪个值」用，不参与任何判定）

    private(set) var lastCreateOrderRequest: CreateOrderRequest?
    private(set) var lastOrderId: Int64?
    private(set) var lastRespondAction: OrderRespondAction?
    private(set) var lastKeepWaitingEndpoint: KeepWaitingEndpoint?
    private(set) var lastReviewRequest: CreateReviewRequest?
    private(set) var lastIntroCallDecision: IntroCallDecision?
    private(set) var lastWantsDispatch: Bool?

    private func record(_ method: String = #function) {
        calls.append(method)
        callCounts[method, default: 0] += 1
    }

    // MARK: - OrderServing

    func createOrder(_ request: CreateOrderRequest) async throws -> OrderResponse {
        record()
        lastCreateOrderRequest = request
        return try createOrderResult.get()
    }

    func myOrders() async throws -> PagedOrderResponse {
        record()
        return try myOrdersResult.get()
    }

    func activeOrder() async throws -> ActiveOrderEnvelope {
        record()
        return try activeOrderResult.get()
    }

    /// 🚩 **按状态分流**：调用方（`startAuxiliaryLoad`）对这两态各打一次，
    /// 而它们要能返回**不同**的内容 —— 否则「`PENDING_ACCEPT` 那一条被漏掉」
    /// 与「两条都拉了」在替身这边长得一模一样，用例分辨不出来。
    func volunteerOrders(status: RunOrderStatus) async throws -> PagedOrderResponse {
        record()
        lastVolunteerOrdersStatuses.append(status)
        switch status {
        case .pendingAccept: return try pendingAcceptOrdersResult.get()
        default: return try scheduledOrdersResult.get()
        }
    }

    func orderDetail(orderId: Int64) async throws -> OrderDetailResponse {
        record()
        lastOrderId = orderId
        if let orderDetailGate { await orderDetailGate() }
        return try next(&orderDetailResults, fallback: orderDetailResult).get()
    }

    func availableOrders() async throws -> [AvailableOrderResponse] {
        record()
        return try availableOrdersResult.get()
    }

    @discardableResult
    func cancel(orderId: Int64, reason: OrderCancelReason?) async throws -> CancelOrderResponse {
        record("cancel(orderId:)") // 既有用例按这个名字数调用；加了 reason 参数后 `#function` 会变

        lastOrderId = orderId
        lastCancelReason = reason
        return try cancelResult.get()
    }

    func respond(orderId: Int64, action: OrderRespondAction) async throws {
        record()
        lastOrderId = orderId
        lastRespondAction = action
        return try respondResult.get()
    }

    func enRoute(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try enRouteResult.get()
    }

    func arrived(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        if arrivedDelayNanoseconds > 0 { try? await Task.sleep(nanoseconds: arrivedDelayNanoseconds) }
        return try arrivedResult.get()
    }

    func startService(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try startServiceResult.get()
    }

    func finish(orderId: Int64) async throws -> FinishOrderResponse {
        record()
        lastOrderId = orderId
        return try finishResult.get()
    }

    func confirmDeparture(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try confirmDepartureResult.get()
    }

    func sendQuickMessage(_ code: QuickMessageCode, orderId: Int64) async throws -> OrderNudgeResponse {
        record()
        lastOrderId = orderId
        lastQuickMessageCode = code
        return try quickMessageResult.get()
    }

    func ringRunner(orderId: Int64) async throws -> OrderNudgeResponse {
        record()
        lastOrderId = orderId
        return try ringRunnerResult.get()
    }

    func registerLiveActivityToken(_ hexToken: String, orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try liveActivityTokenResult.get()
    }

    func endWaiting(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try endWaitingResult.get()
    }

    func pauseRun(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try pauseRunResult.get()
    }

    func resumeRun(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try resumeRunResult.get()
    }

    func updateRunnerMessage(_ text: String, orderId: Int64) async throws -> RunnerMessageResponse {
        record()
        lastOrderId = orderId
        lastRunnerMessageText = text
        return try runnerMessageResult.get()
    }

    func keepWaiting(_ endpoint: KeepWaitingEndpoint, orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        lastKeepWaitingEndpoint = endpoint
        return try keepWaitingResult.get()
    }

    func submitReview(_ request: CreateReviewRequest, orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        lastReviewRequest = request
        return try submitReviewResult.get()
    }

    func reviews(orderId: Int64) async throws -> OrderReviewEnvelope {
        record()
        lastOrderId = orderId
        return try reviewsResult.get()
    }

    func statusLogs(orderId: Int64) async throws -> [OrderStatusLog] {
        record()
        lastOrderId = orderId
        return try statusLogsResult.get()
    }

    func departure(orderId: Int64) async throws -> VolunteerDepartureResponse {
        record()
        lastOrderId = orderId
        return try departureResult.get()
    }

    func departures(page: Int, size: Int) async throws -> PageVolunteerDepartureResponse {
        record()
        lastDeparturesPage = page
        return try departuresResult.get()
    }

    func introCallView(orderId: Int64) async throws -> IntroCallView {
        record()
        lastOrderId = orderId
        return try introCallViewResult.get()
    }

    func submitIntroCallDecision(_ decision: IntroCallDecision, orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        lastIntroCallDecision = decision
        return try submitIntroCallDecisionResult.get()
    }

    func notifyIntroCallIncoming(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try notifyIntroCallIncomingResult.get()
    }

    func confirmIntroCallPlan(orderId: Int64, version: Int) async throws -> IntroCallPlanConfirmation {
        record()
        lastOrderId = orderId
        lastConfirmedPlanVersion = version
        return try confirmIntroCallPlanResult.get()
    }

    func startLiveShare(orderId: Int64) async throws -> ShareLinkResponse {
        record()
        lastOrderId = orderId
        return try startLiveShareResult.get()
    }

    func stopLiveShare(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try stopLiveShareResult.get()
    }

    func volunteerLocation() async throws -> VolunteerLocationResponse {
        record()
        return try volunteerLocationResult.get()
    }

    func dispatchSummary() async throws -> VolunteerDispatchSummaryResponse {
        record()
        return try next(&dispatchSummaryResults, fallback: dispatchSummaryResult).get()
    }

    func setDispatchStatus(wantsDispatch: Bool) async throws {
        record()
        lastWantsDispatch = wantsDispatch
        return try setDispatchStatusResult.get()
    }
}

// 写在类外、同一个文件里：仍能用 `record()`（同文件的扩展看得见 private），又不让类体超过上限（SwiftLint 棘轮 #488）。
extension FakeOrderService {
    func pendingInvites() async throws -> PendingInvitesResponse {
        record()
        return try pendingInvitesResult.get()
    }
}

// 放在扩展里：类体已到 SwiftLint 的 250 行上限。
extension FakeOrderService {
    func confirmSafe(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        return try confirmSafeResult.get()
    }
}

// 放在扩展里：类体已到 SwiftLint 的 250 行上限。「让陪跑员的手机响」的结果在视图模型那一层注入
// （`BlindRingVolunteerViewModel.ring(send:)`），这里只满足协议。
extension FakeOrderService {
    func ringVolunteer(orderId: Int64) async throws -> OrderNudgeResponse {
        record()
        throw NotStubbed(method: "ringVolunteer")
    }
}

// 放在类体外：类体已到 SwiftLint 的 250 行上限。
extension FakeOrderService {
    struct NearbyStub {
        var result: Result<NearbyVolunteersResponse, Error> = .failure(NotStubbed(method: "nearbyVolunteers"))
        var results: [Result<NearbyVolunteersResponse, Error>] = []
        /// 挂住 `nearbyVolunteers` 的钩子（同 `orderDetailGate`）。
        var gate: (@MainActor @Sendable () async -> Void)?
        var lastCoordinate: [Double]?
    }

    func nearbyVolunteers(latitude: Double, longitude: Double) async throws -> NearbyVolunteersResponse {
        record()
        nearby.lastCoordinate = [latitude, longitude]
        if let gate = nearby.gate { await gate() }
        return try next(&nearby.results, fallback: nearby.result).get()
    }

    private func next<T>(_ queue: inout [Result<T, Error>], fallback: Result<T, Error>) -> Result<T, Error> {
        queue.isEmpty ? fallback : queue.removeFirst()
    }
}
