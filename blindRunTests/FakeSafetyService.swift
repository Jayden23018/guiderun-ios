import Foundation
@testable import blindRun

/// `SafetyServing` 的测试替身。规矩照抄 `FakeAuthService`：
///
/// 1. **不许含任何业务判定**（`if` / `switch` / 校验 / 状态机）。每个方法只做两件事：
///    记一笔调用、返回构造时注入的罐装值。
/// 2. **默认是失败而不是成功**：没打桩的方法抛 `NotStubbed`。
///
/// 这两条对求助这一片格外要紧：被替换掉的 `EmergencyAPIClientStub` 会按 path 分支决定返回什么，
/// 于是「这条链路在什么条件下才发请求」这个判定同时存在于被测代码和替身里 ——
/// 而它正是 `AGENTS.md` §6 那几条红线本身。
final class FakeSafetyService: SafetyServing, @unchecked Sendable {

    struct NotStubbed: Error, CustomStringConvertible {
        let method: String
        var description: String { "FakeSafetyService.\(method) 没有打桩" }
    }

    /// 调用顺序，元素是 `#function`（如 `"triggerEmergency(_:)"`）。
    /// 「一次双击只准发一条求助」这类断言读的就是它的长度。
    private(set) var calls: [String] = []

    var triggerEmergencyResult: Result<EmergencyTriggerResponse, Error> = .failure(NotStubbed(method: "triggerEmergency"))
    var activeEmergencyResult: Result<EmergencyActiveEnvelope, Error> = .failure(NotStubbed(method: "activeEmergency"))
    var cancelEmergencyResult: Result<EmergencyCancelResponse, Error> = .failure(NotStubbed(method: "cancelEmergencyByOwner"))
    var acknowledgeEmergencyResult: Result<VolunteerEmergencyAcknowledgement, Error> = .failure(NotStubbed(method: "acknowledgeEmergencyAsVolunteer"))
    var introCallResult: Result<IntroCallView, Error> = .failure(NotStubbed(method: "introCall"))
    var submitIntroCallDecisionResult: Result<Void, Error> = .success(())
    var reportIntroCallUnreachableResult: Result<Void, Error> = .success(())
    var submitIntroCallPlanResult: Result<IntroCallPlanView, Error> = .failure(NotStubbed(method: "submitIntroCallPlan"))
    private(set) var lastIntroCallPlan: IntroCallPlanRequest?
    /// `.failure` = 订单详情读不到（通话磨合期后端对志愿者就是 403）。
    var matchedOrderResult: Result<OrderDetailResponse, Error> = .failure(NotStubbed(method: "matchedOrder"))
    var orderTrackResult: Result<OrderTrackResponse, Error> = .failure(NotStubbed(method: "orderTrack"))
    var orderLocationAddressResult: Result<OrderLocationAddressResponse, Error> = .failure(NotStubbed(method: "orderLocationAddress"))
    var submitSupportTicketResult: Result<Void, Error> = .success(())
    var myTicketsResult: Result<[SupportTicketSummary], Error> = .failure(NotStubbed(method: "myTickets"))
    var reportResult: Result<UserReportTicket, Error> = .failure(NotStubbed(method: "report"))
    var reportableCounterpartsResult: Result<[ReportableCounterpart], Error> = .failure(NotStubbed(method: "reportableCounterparts"))
    var blockUserResult: Result<Void, Error> = .failure(NotStubbed(method: "blockUser"))
    var unblockUserResult: Result<Void, Error> = .failure(NotStubbed(method: "unblockUser"))
    var blockedUsersResult: Result<[BlockedUserResponse], Error> = .failure(NotStubbed(method: "blockedUsers"))
    private(set) var lastReport: UserReportRequest?
    private(set) var lastBlockedUserId: Int64?
    private(set) var lastUnblockedUserId: Int64?

    /// 每次 `triggerEmergency` 之前多睡这么久。制造「请求在飞、第二次点击进来了」的窗口用。
    var triggerDelayNanoseconds: UInt64 = 0
    /// 每次 `reportableCounterparts` 之前多睡这么久。制造取数竞态用。
    var reportableCounterpartsDelayNanoseconds: UInt64 = 0

    /// 最后一次收到的参数。断言「传下去的是哪个值」用，不参与任何判定。
    private(set) var lastTriggerRequest: EmergencyTriggerRequest?
    private(set) var lastEventId: Int64?
    private(set) var lastOrderId: Int64?
    private(set) var lastIntroCallDecision: IntroCallDecision?
    private(set) var lastSupportTicket: SupportTicketRequest?
    /// 全部 orderId 的到达顺序，`introCall` / `matchedOrder` / `orderTrack` 共用。
    private(set) var orderIds: [Int64] = []

    private func record(_ method: String = #function) {
        calls.append(method)
    }

    func triggerEmergency(_ request: EmergencyTriggerRequest) async throws -> EmergencyTriggerResponse {
        record()
        lastTriggerRequest = request
        if triggerDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: triggerDelayNanoseconds)
        }
        return try triggerEmergencyResult.get()
    }

    func activeEmergency() async throws -> EmergencyActiveEnvelope {
        record()
        return try activeEmergencyResult.get()
    }

    func cancelEmergencyByOwner(eventId: Int64) async throws -> EmergencyCancelResponse {
        record()
        lastEventId = eventId
        return try cancelEmergencyResult.get()
    }

    func acknowledgeEmergencyAsVolunteer(eventId: Int64) async throws -> VolunteerEmergencyAcknowledgement {
        record()
        lastEventId = eventId
        return try acknowledgeEmergencyResult.get()
    }

    func introCall(orderId: Int64) async throws -> IntroCallView {
        record()
        lastOrderId = orderId
        orderIds.append(orderId)
        return try introCallResult.get()
    }

    func submitIntroCallDecision(orderId: Int64, decision: IntroCallDecision) async throws {
        record()
        lastOrderId = orderId
        lastIntroCallDecision = decision
        orderIds.append(orderId)
        return try submitIntroCallDecisionResult.get()
    }

    func reportIntroCallUnreachable(orderId: Int64) async throws {
        record()
        lastOrderId = orderId
        orderIds.append(orderId)
        return try reportIntroCallUnreachableResult.get()
    }

    func submitIntroCallPlan(orderId: Int64, plan: IntroCallPlanRequest) async throws -> IntroCallPlanView {
        record()
        lastOrderId = orderId
        lastIntroCallPlan = plan
        orderIds.append(orderId)
        return try submitIntroCallPlanResult.get()
    }

    func matchedOrder(orderId: Int64) async throws -> OrderDetailResponse {
        record()
        lastOrderId = orderId
        orderIds.append(orderId)
        return try matchedOrderResult.get()
    }

    func orderTrack(orderId: Int64) async throws -> OrderTrackResponse {
        record()
        lastOrderId = orderId
        orderIds.append(orderId)
        return try orderTrackResult.get()
    }

    func orderLocationAddress(orderId: Int64) async throws -> OrderLocationAddressResponse {
        record()
        lastOrderId = orderId
        orderIds.append(orderId)
        return try orderLocationAddressResult.get()
    }

    func submitSupportTicket(_ request: SupportTicketRequest) async throws {
        record()
        lastSupportTicket = request
        return try submitSupportTicketResult.get()
    }

    func myTickets() async throws -> [SupportTicketSummary] {
        record()
        return try myTicketsResult.get()
    }

    func report(_ request: UserReportRequest) async throws -> UserReportTicket {
        record()
        lastReport = request
        return try reportResult.get()
    }

    func reportableCounterparts(orderId: Int64) async throws -> [ReportableCounterpart] {
        record()
        lastOrderId = orderId
        orderIds.append(orderId)
        // 取发出那一刻的罐装值，再等：演「旧请求还在路上，新请求已经回来」。等待可被取消（同真实请求）。
        let result = reportableCounterpartsResult
        if reportableCounterpartsDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: reportableCounterpartsDelayNanoseconds)
        }
        return try result.get()
    }

    func blockUser(userId: Int64) async throws {
        record()
        lastBlockedUserId = userId
        return try blockUserResult.get()
    }

    func unblockUser(userId: Int64) async throws {
        record()
        lastUnblockedUserId = userId
        return try unblockUserResult.get()
    }

    func blockedUsers() async throws -> [BlockedUserResponse] {
        record()
        return try blockedUsersResult.get()
    }
}
