import ActivityKit
import Foundation

// MARK: - 实时活动的推送 token 上报（backend#950，契约在后端 `docs/live-activity.md`）
//
// 两种 token：
// - **update token**：每张卡一个（`Activity.pushTokenUpdates`）。盲人传 `/api/devices/blind-live-activity-token`，
//   陪跑员传 `/api/devices/live-activity-token`。上传成功后后端就按订单状态推 `update` / `end`。
// - **push-to-start token**：每种卡一个（`Activity<…>.pushToStartTokenUpdates`，iOS 17.2+），挂在设备上，
//   传 `/api/devices/live-activity-start-token`。开跑前 30 分钟后端用它远程起卡。
//
// 跑步卡（`RunLiveActivityAttributes`）不在这里：后端没有它的 token 端点，开跑后后端 `end` 掉前两张卡，
// 「交给 App 本地的跑步卡」（契约原文）。

/// 一张卡的 update token 什么时候传、传成了没有。两个控制器各持一个，按卡的 `activity.id` 记。
///
/// 规则：
/// - 卡当前这一屏后端收 token（`acceptsNow`）才传；不收的先存着，下次本地更新（`retry`）再看。
/// - 同一张卡同一个 token 成功传过就不再传；系统轮换了 token 就传新的。
/// - 失败只留日志，`retry` 时再传。后果只是锁屏不随后端刷新，App 内不受影响。
@MainActor
final class LiveActivityUpdateTokenReporter {
    typealias Upload = @MainActor @Sendable (_ orderID: Int64, _ hexToken: String) async throws -> Void

    /// 由 `AppState` 装配时注入（环境可以在运行时切换，必须打当下那一个）。
    var upload: Upload?

    private struct Pending: Equatable {
        let orderID: Int64
        let token: String
    }

    /// 系统给的最新 token，按卡记。
    private var latest: [String: Pending] = [:]
    /// 后端已经收下（2xx）的 token，按卡记。
    private var accepted: [String: String] = [:]
    /// 正在传的 token，防止同一个 token 并发传两次。
    private var inFlight: [String: String] = [:]

    /// 系统给了（新）token。
    func receive(hexToken: String, activityID: String, orderID: Int64, acceptsNow: Bool) async {
        latest[activityID] = Pending(orderID: orderID, token: hexToken)
        await retry(activityID: activityID, acceptsNow: acceptsNow)
    }

    /// 有存着、还没被后端收下的 token，且这一屏后端收，就传。
    func retry(activityID: String, acceptsNow: Bool) async {
        guard acceptsNow,
              let pending = latest[activityID],
              accepted[activityID] != pending.token,
              inFlight[activityID] != pending.token,
              let upload else { return }
        inFlight[activityID] = pending.token
        do {
            try await upload(pending.orderID, pending.token)
            if latest[activityID] == pending { accepted[activityID] = pending.token }
        } catch {
            NSLog("[AidRun] 上传实时活动推送 token 失败：%@", String(describing: error))
        }
        if inFlight[activityID] == pending.token { inFlight[activityID] = nil }
    }

    /// 后端收下过这张卡的 token ⇒ 这张卡由后端推送驱动（本地更新不许把它往回改，见各控制器）。
    func isPushDriven(activityID: String) -> Bool {
        accepted[activityID] != nil
    }

    /// 让下一次 `retry` 重传这张卡的 token（例如收掉同一单的重复卡之后，后端存的可能是被收掉那张的）。
    func markNeedsResend(activityID: String) {
        accepted[activityID] = nil
    }

    func forget(activityID: String) {
        latest[activityID] = nil
        accepted[activityID] = nil
        inFlight[activityID] = nil
    }

    /// 退出登录：后端那边的 token 已随登出作废（契约：登出收起这个账号在所有设备上的卡）。
    func forgetAll() {
        latest = [:]
        accepted = [:]
        inFlight = [:]
    }
}

/// 盯住某一类卡：已在锁屏上的、之后新起的（含后端远程起的），每张都订阅它的 `pushTokenUpdates`。
///
/// 远程起卡后系统会在后台唤醒 App 交 token（Apple《Starting and updating Live Activities with ActivityKit
/// push notifications》），所以要从 App 启动就开始盯 `activityUpdates`，不能等页面出来。
@available(iOS 16.2, *)
@MainActor
final class LiveActivityTokenWatcher<Attributes: ActivityAttributes> {
    typealias OnToken = @MainActor (_ activity: Activity<Attributes>, _ hexToken: String) async -> Void

    private let onToken: OnToken
    private var tokenTasks: [String: Task<Void, Never>] = [:]
    private var systemTask: Task<Void, Never>?

    init(onToken: @escaping OnToken) {
        self.onToken = onToken
    }

    /// 启动时调一次。重复调用无害。
    func watchSystem() {
        guard systemTask == nil else { return }
        for activity in Activity<Attributes>.activities { watch(activity) }
        systemTask = Task { [weak self] in
            for await activity in Activity<Attributes>.activityUpdates {
                self?.watch(activity)
            }
        }
    }

    /// 订阅一张卡的 token。同一张卡只订阅一次。
    func watch(_ activity: Activity<Attributes>) {
        guard tokenTasks[activity.id] == nil else { return }
        tokenTasks[activity.id] = Task { [weak self] in
            for await data in activity.pushTokenUpdates {
                let hex = LiveActivityTokenHex.string(data)
                NSLog("[AidRun] 实时活动拿到推送 token（%d 位）", hex.count)
                await self?.onToken(activity, hex)
            }
            // 卡结束后序列跟着结束：放掉这一项，不让字典随订单数一直长。
            self?.tokenTasks[activity.id] = nil
        }
    }

    func stop(activityID: String) {
        tokenTasks.removeValue(forKey: activityID)?.cancel()
    }
}

enum LiveActivityTokenHex {
    /// 后端要十六进制（`^[0-9a-fA-F]{32,512}$`），统一小写。
    static func string(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - push-to-start token

/// push-to-start token 的上报（iOS 17.2+）。盲人传 `BlindOrderActivityAttributes` 的，陪跑员传 `GuideRunAttributes` 的
/// （后端按角色选 `attributes-type`，传错类型远程起卡会静默失败）。
///
/// 要带本机 APNs device token：后端把它挂在设备行上，登出 `DELETE /api/devices/apns` 时一起删。
/// 所以登出后本地记忆也要清（`forget`），再登录时重新传。
@MainActor
final class LiveActivityPushToStartReporter {
    static let shared = LiveActivityPushToStartReporter()

    enum CardKind: Equatable {
        case blindOrder
        case guideRun
    }

    /// 上传时的账号与设备。任何一项变了都要重传。
    struct Context: Equatable {
        let deviceToken: String
        let userID: Int64
        let role: UserRole
        let environment: String
    }

    typealias Upload = @MainActor @Sendable (_ deviceToken: String, _ pushToStartToken: String) async throws -> Void

    var upload: Upload?
    /// 当前登录的账号与本机 device token。没登录、没角色、还没拿到 device token 时返回 nil。
    var context: (@MainActor () -> Context?)?

    private var tokens: [CardKind: String] = [:]
    private var reported: (context: Context, token: String)?
    private var inFlight: (context: Context, token: String)?
    /// `forget` 一次加一。登出前发出、登出后才回来的上传不许记成「传过了」：后端已经删了它。
    private var generation = 0
    private var observing = false

    init() {}

    /// 这个角色该传哪种卡的 token。跑者传盲人卡，陪跑员传陪跑员卡，其余不传。
    nonisolated static func kind(for role: UserRole) -> CardKind? {
        switch role {
        case .blind: return .blindOrder
        case .volunteer: return .guideRun
        case .unset: return nil
        }
    }

    func receive(hexToken: String, for kind: CardKind) async {
        tokens[kind] = hexToken
        await reportIfNeeded()
    }

    /// 拿到新 token、device token 上报过、换角色、回前台时调。没变就什么都不做。
    func reportIfNeeded() async {
        guard let context = context?(),
              let kind = Self.kind(for: context.role),
              let token = tokens[kind],
              let upload else { return }
        if let reported, reported.context == context, reported.token == token { return }
        if let inFlight, inFlight.context == context, inFlight.token == token { return }
        inFlight = (context, token)
        let startedIn = generation
        do {
            try await upload(context.deviceToken, token)
            if generation == startedIn { reported = (context, token) }
        } catch {
            NSLog("[AidRun] 上传实时活动 push-to-start token 失败：%@", String(describing: error))
        }
        if let current = inFlight, current.context == context, current.token == token { inFlight = nil }
    }

    /// 会话结束：后端随设备解绑删了它，下次登录要重传。系统给的 token 本身不变，留着。
    func forget() {
        generation += 1
        reported = nil
        inFlight = nil
    }

    /// App 启动时调一次。低于 iOS 17.2 没有 push-to-start，什么都不做（开跑前 30 分钟的卡由 App 打开时本地起）。
    func startObserving() {
        guard !observing else { return }
        observing = true
        guard #available(iOS 17.2, *) else { return }
        Task { [weak self] in
            for await data in Activity<BlindOrderActivityAttributes>.pushToStartTokenUpdates {
                await self?.receive(hexToken: LiveActivityTokenHex.string(data), for: .blindOrder)
            }
        }
        Task { [weak self] in
            for await data in Activity<GuideRunAttributes>.pushToStartTokenUpdates {
                await self?.receive(hexToken: LiveActivityTokenHex.string(data), for: .guideRun)
            }
        }
    }

    #if DEBUG
    var tokensForTesting: [CardKind: String] { tokens }
    #endif
}

// MARK: - 本地更新与推送不打架

/// App 在前台时本地更新，后端同时在推。手上的订单可能比卡上那一屏旧（几秒前拉的、首页缓存、到点定时器带的那一份），
/// 直接写会把后端刚推的下一屏改回去。
///
/// 规则：后端已收下这张卡的 token（推送在驱动它）时，本地只许原地更新或往前走；往回走交给推送
/// （换人、重新匹配这类真的往回走，后端在状态迁移时都会推）。没收下 token（没推送能力、上传失败、iOS 低版本）时
/// 本地照旧说了算。收卡的那一屏（取消 / 没找到 / 已结束）不比，`rank` 传 `nil`。
///
/// ponytail: 只按「哪一屏」比先后，不比同一屏里的细节（距离、ETA）——两边都来自服务端，差几秒无害。
/// 后端的 token 12 小时过期后推送就停了，而这里仍当它在推；那时只是往回走要等 App 拿到新 token，往前走不受影响。
enum LiveActivityLocalUpdatePolicy {
    static func allows(currentRank: Int?, proposedRank: Int?, pushDriven: Bool) -> Bool {
        guard pushDriven, let currentRank, let proposedRank else { return true }
        return proposedRank >= currentRank
    }
}
