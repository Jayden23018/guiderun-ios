import Combine
import CoreLocation
import Foundation
import UIKit

enum LiveEscortHealthState: Equatable, Sendable {
    case idle
    case waitingForLocation
    case permissionRequired
    /// 已授权但「精确位置」关闭（盲人端 #373，两端 #407）：同行位置已暂停共享。带上角色，两端的后果不一样。
    /// `running`：已进 `IN_PROGRESS`。进跑步时状态变化，根视图再念一次（后端只在跑步中按失联升级求助）。
    case preciseLocationOff(UserRole, running: Bool)
    case networkDisconnected
    case active(background: Bool)
    /// 同行态里本机还没有这一角色的位置轨迹同意（#368）：不开定位、不上报，同意页正盖在界面上。
    /// 横幅不另说一遍 —— 同意页自己在念。
    case trackConsentRequired
    /// 这一单拒绝了位置共享（#368）。横幅常驻并播报一次，说清后果与出路。
    /// 带上目的：两个角色的出路不一样（盲人打电话、陪跑员可取消），见 `escortDeclinedFeedback`。
    case locationSharingDeclined(PrivacyConsentPurpose)

    var userMessage: String? {
        switch self {
        case .idle: return nil
        case .waitingForLocation: return "设备位置暂时不可用，已暂停同行位置共享。"
        case .permissionRequired: return "定位权限已关闭，同行位置与路线记录已暂停，请前往系统设置开启。"
        case .preciseLocationOff(let role, let running):
            return EscortPreciseLocationCopy.message(role: role, running: running)
        case .networkDisconnected: return "网络连接已中断，同行位置将在重连后自动恢复。"
        case .active(let background) where background:
            return "路线记录正在运行，锁屏后仍会持续使用定位，可能增加电量消耗。"
        case .active:
            return "同行位置共享已开启，锁屏后也会继续；跑步开始后会记录路线。"
        case .trackConsentRequired:
            return nil
        case .locationSharingDeclined(let purpose):
            return purpose.escortDeclinedFeedback
        }
    }
}

/// 同行定位前的位置轨迹同意（#368）的读写。协调器不认识持久化，由 `AppState` 装配成它自己的唯一入口。
struct LiveEscortTrackConsent {
    let isGranted: @MainActor (PrivacyConsentPurpose) -> Bool
    let record: @MainActor (PrivacyConsentPurpose) -> Void

    /// 直接构造协调器的单测用（它们测的不是这道闸）。
    /// `AppState` 装配时一定换成真实的 —— `LocationTrackConsentTests` 钉住，否则这里就是一道「默认放行」的闸。
    static let grantedForTesting = LiveEscortTrackConsent(isGranted: { _ in true }, record: { _ in })
}

/// App 生命周期内唯一的同行会话所有者。ViewModel 只提交权威订单状态，不自行发位置或转换坐标。
@MainActor
final class LiveEscortSessionCoordinator: ObservableObject {
    nonisolated static let peerFreshness: TimeInterval = 15
    nonisolated static let reportInterval: TimeInterval = 5

    /// 锁屏卡刷新的节流间隔。与盲人端订单页共用 `AppConstants.Timing.trackRefreshInterval`：
    /// 两边拉的是同一个 `GET /api/orders/{id}/track`，盲人端推过来一次就算一次
    /// （见 `submitTrackStats`），所以盲人端不会因为多了锁屏卡而多发请求。
    nonisolated static let liveActivityRefreshInterval: TimeInterval = AppConstants.Timing.trackRefreshInterval

    @Published private(set) var healthState: LiveEscortHealthState = .idle
    @Published private(set) var activeOrderID: Int64?
    @Published private(set) var activeStatus: RunOrderStatus?
    /// 跑不跑、按哪个状态跑（`sessionStatus`）的判据，含 `.unknown` 规则（#609），与 `activeStatus` 同几处写；`.unknown` 只记事件名日志。
    private var statusMemory = LiveEscortStatusMemory()
    var now: () -> Date = Date.init // 判据读的时钟。单测换掉它推进时间（#609 的上限），同 `trackConsent` 的属性注入写法
    /// 同行态里等着用户回答的位置轨迹同意。非 nil 时根视图盖同意页（`EscortTrackConsentOverlay`）。
    @Published private(set) var pendingTrackConsent: PrivacyConsentPurpose?

    var trackConsent: LiveEscortTrackConsent = .grantedForTesting {
        didSet { scheduleReconcile() }
    }
    /// 拒绝过位置共享的单（按「角色:订单号」记）。「这一单不再问」—— 只在本次进程里记，重启 App 会再问一次。
    /// 换 token / 换 WS 实例走的 `reset(clearIdentity: false)` **不清它**：否则跑步中刷新一次凭证，
    /// 同一单就会再弹一次同意页。带角色是因为同一台手机上同一单的两端是两个人。
    private var declinedTrackConsentKeys: Set<String> = []

    private var activeDeclineKey: String? {
        guard let activeOrderID, let role else { return nil }
        return "\(role.rawValue):\(activeOrderID)"
    }

    private var hasDeclinedTrackConsentForActiveOrder: Bool {
        activeDeclineKey.map(declinedTrackConsentKeys.contains) ?? false
    }

    /// 同行态同意页上发生的、陪跑员首页要跟着处理的两件事（#420）。
    enum TrackConsentQuestionEvent: Equatable {
        /// 同意页盖上来了。首页手上那张同目的的同意页要让开，同一个问题只问一次。
        case asked(PrivacyConsentPurpose)
        /// 按了「先不同意」。陪跑员这边也算拒绝恢复待命（负责人 2026-10-15 定）。
        case declined(PrivacyConsentPurpose)
    }

    /// 只有陪跑员首页挂（`VolunteerHomeViewModel.configure`）。同意不发事件：同意记录是同一条，首页那一问的守卫自然不成立。
    var onTrackConsentQuestion: (@MainActor (TrackConsentQuestionEvent) -> Void)?

    /// 这一单此刻要不要（或正在）问位置轨迹同意。**同步判**，不等下一拍的 reconcile ——
    /// 陪跑员首页刚把订单交进来就要知道该不该让开，等 `pendingTrackConsent` 置上再收会先闪出一张（#420）。
    /// `evaluateSession` 置 `pendingTrackConsent` 也只读它，两处不会漂开。
    var needsTrackConsentForActiveOrder: Bool {
        identityKey != nil && role != nil && isSessionEligible
            && !hasTrackConsent && !hasDeclinedTrackConsentForActiveOrder
    }

    private let realtimeCoordinator: AppRealtimeCoordinator
    private let reportInterval: TimeInterval
    private let sendLocation: @MainActor @Sendable (WebSocketService, LocatedCoordinate, RunMotionSnapshot?) async -> Void
    private let batteryLevel: @MainActor () -> Double?
    /// 本机步数 / 步频 / 相对海拔（跑后运动记录，D3）。只在 `IN_PROGRESS` 且连着云端 WS 时采。
    private let motionRecorder: any RunMotionRecording
    private weak var webSocketService: WebSocketService?
    private weak var locationService: LocationService?
    private var role: UserRole?
    private var identityKey: String?
    private var reportTask: Task<Void, Never>?
    private var reconcileTask: Task<Void, Never>?
    private var sendTask: Task<Void, Never>?
    private var sendGeneration: UInt64 = 0
    private var shouldSendLatestAfterCurrent = false
    private var cancellables: Set<AnyCancellable> = []
    private var lastSentAt: Date?
    /// 本单已经在哪个阶段申请过临时精确位置。出发阶段一次、跑步中一次（若那时已过期），不重复弹。
    private var lastPreciseLocationRequest: PreciseLocationRequestKey?

    // MARK: 锁屏实时活动
    //
    // 起停挂在这里而不是两端各自的订单页上：`updateOwnedOrder` / `clearOwnedOrder` 是两端
    // **共用的漏斗**（盲人端 5 个调用点、志愿者端 4 个），挂一次就两端都有，
    // 且不需要碰 `blindRun/Volunteer/**`。

    /// 拉三个数字的方式。由 `AppState` 在装配时注入（协调器自己不认识 `SafetyServing`）。
    ///
    /// **只有陪跑员端会真的用到它**：盲人端的订单页本来就每 10 秒拉一次 `/track`，
    /// 拉到就通过 `submitTrackStats` 推过来，节流器随之复位，这里就不会重复发请求。
    /// 陪跑员端那半屏的数字在 `blindRun/Volunteer/**` 里（本轮不可改），所以由这里自己拉。
    var trackStatsProvider: (@MainActor @Sendable (Int64) async throws -> TrackStats)?

    private var liveActivityPartnerName: String?
    /// 陪跑员端 v2 跑步卡的「/ 5.00 公里」与进度条。由陪跑员订单页喂进来。
    private var liveActivityTargetMeters: Int?
    private var lastLiveActivityRefreshAt: Date?
    private var latestTrackStats: TrackStats?
    private var liveActivityRefreshTask: Task<Void, Never>?

    #if DEBUG
    private(set) var reconciliationCountForTesting = 0
    #endif

    init(
        realtimeCoordinator: AppRealtimeCoordinator,
        reportInterval: TimeInterval = LiveEscortSessionCoordinator.reportInterval,
        motionRecorder: any RunMotionRecording = CoreMotionRunRecorder(),
        batteryLevel: @escaping @MainActor () -> Double? = {
            UIDevice.current.isBatteryMonitoringEnabled = true
            return RunMotionSnapshot.normalizedBatteryLevel(UIDevice.current.batteryLevel)
        },
        sendLocation: @escaping @MainActor @Sendable (WebSocketService, LocatedCoordinate, RunMotionSnapshot?) async -> Void = { service, sample, motion in
            #if DEBUG
            if ProcessInfo.processInfo.environment["AIDRUN_UI_TEST_HANG_ESCORT_SEND"] == "1" {
                await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
                return
            }
            #endif
            service.sendLocationUpdate(LiveEscortSessionCoordinator.locationMessage(sample: sample, motion: motion))
        }
    ) {
        self.realtimeCoordinator = realtimeCoordinator
        self.reportInterval = reportInterval
        self.motionRecorder = motionRecorder
        self.sendLocation = sendLocation
        self.batteryLevel = batteryLevel
    }

    var isSessionEligible: Bool { statusMemory.runsSession(now: now()) }
    private var sessionStatus: RunOrderStatus? { statusMemory.sessionStatus(now: now()) }

    private var hasTrackConsent: Bool {
        guard let purpose = PrivacyConsentPurpose.locationTrack(for: role) else { return false }
        return trackConsent.isGranted(purpose)
    }

    /// 说明页上同意了（#776）：记下来，立刻开始这一单的同行定位。
    func agreeTrackConsent() {
        guard let purpose = pendingTrackConsent else { return }
        trackConsent.record(purpose)
        pendingTrackConsent = nil
        evaluateSession()
    }

    /// 本角色的同意在别处记下了（例如志愿者在接单开关的同意页上按了同意，而同行态的同意页也正等着）：
    /// 重新判一次，挂着的同意页随之收起、同行定位开始。不重判的话，刚答过的问题会再问一遍，
    /// 在那一页上按「先不同意」还会把一张已经有同意的单记成拒绝。
    func trackConsentDidChange() {
        scheduleReconcile()
    }

    /// 同意页上按了「先不同意」：这一单不再问，横幅说清后果（`healthState` 变化时根视图会念）。
    func declineTrackConsent() {
        guard let purpose = pendingTrackConsent, let key = activeDeclineKey else { return }
        declinedTrackConsentKeys.insert(key)
        pendingTrackConsent = nil
        refreshHealth(now: Date())
        onTrackConsentQuestion?(.declined(purpose))
    }

    func configure(
        identityKey: String?,
        role: UserRole?,
        webSocketService: WebSocketService?,
        locationService: LocationService? = nil
    ) {
        if self.identityKey != identityKey || self.role != role || self.webSocketService !== webSocketService {
            reset(clearIdentity: false)
        }
        self.identityKey = identityKey
        self.role = role
        self.webSocketService = webSocketService
        if let locationService { self.locationService = locationService }
        bindDependencies()
        scheduleReconcile()
    }

    func attachLocationService(_ service: LocationService) {
        locationService = service
        bindDependencies()
        scheduleReconcile()
    }

    func updateOwnedOrder(orderID: Int64, status: RunOrderStatus, plannedEnd: String? = nil) {
        guard activeOrderID != orderID || activeStatus != status else {
            ClientFlowDiagnostics.record(event: "coalesced", operation: "escort-session")
            return
        }
        BlindMidRunDepartureRecord.shared.observe(orderID: orderID, status: status)
        if let previous = activeOrderID, previous != orderID {
            realtimeCoordinator.unregisterActiveOrder(previous)
            pendingTrackConsent = nil
            clearRuntimeSession()
        }
        activeOrderID = orderID
        activeStatus = status
        statusMemory.observe(orderID: orderID, status: status, plannedEnd: plannedEnd, now: now())
        if status == .unknown { ClientFlowDiagnostics.record(event: isSessionEligible ? "unknown-status-kept" : "unknown-status-not-started", operation: "escort-session") }
        realtimeCoordinator.registerActiveOrder(orderID, status: status)

        if status.endsLiveEscortSession {
            // 跑完两端都换绿卡留 30 分钟（稿「五」第二段 · 两端）。排在 `clearOwnedOrder` 前：那里会清掉里程并结束其余跑步卡。
            if #available(iOS 16.2, *), status == .completed {
                RunLiveActivityController.shared.finish(orderID: orderID, stats: latestTrackStats, targetDistanceMeters: liveActivityTargetMeters)
            }
            clearOwnedOrder()
            return
        }
        ClientFlowDiagnostics.record(event: "scheduled", operation: "escort-session")
        scheduleReconcile()
        syncLiveActivity()
    }

    /// 页面手上的这一单离开了活跃态：注销推送登记，再收会话。
    ///
    /// 跑完（`status == .completed`）走 `updateOwnedOrder`：它在收会话之前把跑步卡换成「跑完了」并保留里程。
    /// 直接 `clearOwnedOrder()` 会先收掉跑步卡、清空里程（#1081）。手上没有可靠新状态时（失联转走、结束等待、
    /// 自己取消）传 `nil`，等于原来的 `clearOwnedOrder()`。
    /// 订单页 `apply` 已经把新状态交过 `updateOwnedOrder`，终态时不走这里（会多一次登记和换绿卡请求）。
    func releaseOwnedOrder(_ orderID: Int64, status: RunOrderStatus?) {
        realtimeCoordinator.unregisterActiveOrder(orderID)
        if status == .completed {
            updateOwnedOrder(orderID: orderID, status: .completed)
        } else {
            clearOwnedOrder()
        }
    }

    func clearOwnedOrder() {
        if let activeOrderID { realtimeCoordinator.unregisterActiveOrder(activeOrderID) }
        activeOrderID = nil
        activeStatus = nil
        statusMemory = LiveEscortStatusMemory()
        pendingTrackConsent = nil
        clearRuntimeSession()
    }

    func reset(clearIdentity: Bool = true) {
        clearOwnedOrder()
        if clearIdentity { declinedTrackConsentKeys = [] }
        cancellables.removeAll()
        webSocketService = nil
        if clearIdentity {
            identityKey = nil
            role = nil
            locationService = nil
        }
    }

    func freshPeerCoordinate(now: Date = Date()) -> LocatedCoordinate? {
        guard let orderID = activeOrderID, let role else { return nil }
        let peerRole: RealtimePeerRole = role == .blind ? .volunteer : .blind
        guard let sample = realtimeCoordinator.latestPeerLocation(orderID: orderID, ownerRole: peerRole) else {
            return nil
        }
        let capturedAt = Date(timeIntervalSince1970: TimeInterval(sample.timestampMilliseconds) / 1_000)
        guard PeerLocationFreshness(threshold: Self.peerFreshness).isFresh(capturedAt: capturedAt, now: now) else { return nil }
        return BackendCoordinateNormalizer.backend(
            latitude: sample.latitude,
            longitude: sample.longitude,
            capturedAt: capturedAt
        )
    }

    private func bindDependencies() {
        cancellables.removeAll()
        webSocketService?.$connectionState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                if state.canSendOrQueueMessages, self.isSessionEligible {
                    self.scheduleSendLatest(now: Date())
                }
                self.refreshHealth(now: Date())
            }
            .store(in: &cancellables)
        locationService?.latestDeviceSamplePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sample in
                guard let self, sample != nil else { return }
                if self.isSessionEligible, self.lastSentAt == nil {
                    self.scheduleSendLatest(now: Date())
                }
                self.refreshHealth(now: Date())
            }
            .store(in: &cancellables)
        locationService?.$authorizationStatus
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshHealth(now: Date()) }
            .store(in: &cancellables)
        locationService?.$locationError
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshHealth(now: Date()) }
            .store(in: &cancellables)
    }

    private func scheduleReconcile() {
        reconcileTask?.cancel()
        reconcileTask = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self else { return }
            ClientFlowDiagnostics.record(event: "started", operation: "escort-session")
            self.evaluateSession()
            #if DEBUG
            self.reconciliationCountForTesting += 1
            #endif
            ClientFlowDiagnostics.record(event: "finished", operation: "escort-session")
            self.reconcileTask = nil
        }
    }

    private func evaluateSession() {
        guard identityKey != nil, role != nil, isSessionEligible else {
            pendingTrackConsent = nil
            clearRuntimeSession()
            return
        }
        // #368：开始持续定位之前，本机要有这一角色的位置轨迹同意。没有就**一个点都不开、不发**，
        // 等用户在同意页上回答；拒绝过的单不再问。后端不存这项同意，所以没有记录就当没同意过。
        guard hasTrackConsent else {
            clearRuntimeSession()
            let wasAsking = pendingTrackConsent != nil
            // 判据只走 `needsTrackConsentForActiveOrder` 一处：陪跑员首页靠它同步判该不该让开，两处一漂移就又叠两张（#420）。
            pendingTrackConsent = needsTrackConsentForActiveOrder ? PrivacyConsentPurpose.locationTrack(for: role) : nil
            refreshHealth(now: Date())
            if !wasAsking, let purpose = pendingTrackConsent {
                onTrackConsentQuestion?(.asked(purpose))
            }
            return
        }
        pendingTrackConsent = nil
        // 显式打开定位，不靠 `LocationService` 在授权回调里自己开（那一条不区分有没有同意）。
        // 以同行会话的名义要：会话结束只撤回这一份（`clearRuntimeSession`），不碰预约页、接单开关要的定位（#425）。
        locationService?.startUpdating(for: .escortSession)
        // 三态都允许后台继续共享（#523：陪跑员出发后切去外部导航，位置不能停在出发点）；增强精度只在跑步中。
        let isRunning = sessionStatus == .inProgress
        locationService?.setEscortLocationMode(isRunning ? .running : .sharing)
        syncMotionRecording()
        requestTemporaryPreciseLocationIfNeeded(inProgress: isRunning)
        if reportTask == nil {
            reportTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    try? await Task.sleep(nanoseconds: UInt64(self.reportInterval * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    if !self.isSessionEligible { self.scheduleReconcile() } // `.unknown` 到上限（#609）无事件通知，只有这里会发现
                    self.scheduleSendLatest(now: Date())
                    self.refreshHealth(now: Date())
                    self.refreshLiveActivityIfNeeded(now: Date())
                }
            }
        }
        scheduleSendLatest(now: Date())
        refreshHealth(now: Date())
        // 进 `IN_PROGRESS` 的那一刻先拉一次，否则锁屏卡要顶着「--」等满一个上报周期。
        refreshLiveActivityIfNeeded(now: Date())
    }

    private func scheduleSendLatest(now: Date) {
        guard sendTask == nil else {
            shouldSendLatestAfterCurrent = true
            ClientFlowDiagnostics.record(event: "coalesced", operation: "escort-location-send")
            return
        }
        sendGeneration &+= 1
        let generation = sendGeneration
        sendTask = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self else { return }
            await self.sendLatestLocation(now: now)
            guard generation == self.sendGeneration else { return }
            self.sendTask = nil
            guard self.shouldSendLatestAfterCurrent else { return }
            self.shouldSendLatestAfterCurrent = false
            self.scheduleSendLatest(now: Date())
        }
    }

    private func sendLatestLocation(now: Date) async {
        // 「精确位置」关着时两端都不发（#407）：区域代表点偏差约 5 公里，对端的距离与走散告警按它算会误报，
        // 服务端存下它还会被「播报我的位置」兜底读到（#406）。不传比传错位置诚实。闸与 `refreshHealth` 读同一个判定。
        guard isSessionEligible,
              hasTrackConsent,
              locationService?.isPreciseLocationOff == false,
              webSocketService?.connectionState.canSendOrQueueMessages == true,
              let sample = locationService?.latestEscortBackendSample(now: now) else { return }
        guard let webSocketService else { return }
        ClientFlowDiagnostics.record(event: "started", operation: "escort-location-send")
        // 步数 / 海拔只有 `IN_PROGRESS` 才有意义（后端只在这一态落库）；去会合的路上一律不带。
        var motion = sessionStatus == .inProgress ? motionRecorder.latestSnapshot : nil
        // 电量只有跑者在跑步中才带（V16：后端 ≤20% 时提醒陪跑员）。上报周期 5 秒，满足「每 60 秒至少一次」。
        if sessionStatus == .inProgress, role == .blind, let level = batteryLevel() {
            motion = motion ?? RunMotionSnapshot()
            motion?.batteryLevel = level
        }
        await sendLocation(webSocketService, sample, motion)
        guard !Task.isCancelled, isSessionEligible else { return }
        lastSentAt = now
        ClientFlowDiagnostics.record(event: "finished", operation: "escort-location-send")
    }

    private func refreshHealth(now: Date) {
        guard isSessionEligible else {
            setHealthState(.idle)
            return
        }
        // 排在最前：没有同意时定位根本没开，下面那几档（权限 / 网络 / 样本）说的都不是真正的原因。
        guard hasTrackConsent else {
            if hasDeclinedTrackConsentForActiveOrder, let purpose = PrivacyConsentPurpose.locationTrack(for: role) {
                setHealthState(.locationSharingDeclined(purpose))
            } else {
                setHealthState(.trackConsentRequired)
            }
            return
        }
        guard locationService?.isAuthorized == true else {
            setHealthState(.permissionRequired)
            return
        }
        // 网络断开排在前面：那时同行位置整个停了，比「位置不准」更要紧。
        guard webSocketService?.connectionState == .connected else {
            setHealthState(.networkDisconnected)
            return
        }
        // 排在样本档位之前：模糊位置下样本最旧可能 20 分钟才来一个，
        // 否则会落到「设备位置暂时不可用」，把真正的原因（一个开关）盖住，用户只会去换地方。两端都进这一档（#407）。
        if let role, locationService?.isPreciseLocationOff == true {
            setHealthState(.preciseLocationOff(role, running: sessionStatus == .inProgress))
            return
        }
        // 样本年龄闸在 `latestEscortBackendSample` 里，所以「样本停更超过 60 秒」和
        // 「Core Location 明确报错」在这里是同一条分支 —— 对用户也确实是同一件事。
        // 不需要额外的定时器：上报循环每 `reportInterval`（5 秒）就会走一次这里。
        guard locationService?.latestEscortBackendSample(now: now) != nil else {
            setHealthState(.waitingForLocation)
            return
        }
        setHealthState(.active(background: sessionStatus == .inProgress))
    }

    private func setHealthState(_ nextState: LiveEscortHealthState) {
        guard healthState != nextState else { return }
        healthState = nextState
    }

    // MARK: - 锁屏实时活动

    /// 盲人端订单页拉到 `/track` 之后把数字推过来。
    ///
    /// 推进来就复位节流器 —— 这条路径存在的全部意义就是**不让盲人端因为多了一张锁屏卡
    /// 而多发一倍的 `/track` 请求**。
    func submitTrackStats(_ stats: TrackStats, orderID: Int64) {
        guard orderID == activeOrderID else { return }
        latestTrackStats = stats
        lastLiveActivityRefreshAt = Date()
        syncLiveActivity()
    }

    /// 锁屏卡上的对方**姓氏**（决定源 V11）：跑者端传 `volunteerSurname`，陪跑员端传 `blindSurname`。
    /// 缺失时传 `nil`，卡上不出现名字 —— 不拿掩码名顶替。
    func updateLiveActivityPartnerName(_ name: String?) {
        guard liveActivityPartnerName != name else { return }
        liveActivityPartnerName = name
        syncLiveActivity()
    }

    /// 订单计划距离（陪跑员端跑步卡的目标公里与进度条）。
    func updateLiveActivityTargetDistance(meters: Int?) {
        guard liveActivityTargetMeters != meters else { return }
        liveActivityTargetMeters = meters
        syncLiveActivity()
    }

    private func syncLiveActivity() {
        guard #available(iOS 16.2, *) else { return }
        guard let plan = Self.liveActivityPlan(orderID: activeOrderID, status: sessionStatus, role: role, partnerName: liveActivityPartnerName) else {
            RunLiveActivityController.shared.end()
            return
        }
        RunLiveActivityController.shared.sync(
            orderID: plan.orderID, side: plan.side, partnerName: plan.partnerName,
            stats: latestTrackStats, targetDistanceMeters: liveActivityTargetMeters
        )
    }

    /// 跟着已有的上报循环走，节流到 `liveActivityRefreshInterval`。**不另起定时器。**
    ///
    /// 放在这条循环里而不是放在订单页的 `.task` 里，是因为锁屏卡要在**屏幕关着**的时候
    /// 继续更新，而那时候视图那条轮询未必还在跑；这条循环由后台定位撑着，是全 App
    /// 唯一一条确定还活着的定时链路。
    private func refreshLiveActivityIfNeeded(now: Date) {
        guard #available(iOS 16.2, *), sessionStatus == .inProgress, let orderID = activeOrderID else { return }
        guard let provider = trackStatsProvider else { return }
        if let last = lastLiveActivityRefreshAt,
           now.timeIntervalSince(last) < Self.liveActivityRefreshInterval { return }
        guard liveActivityRefreshTask == nil else { return }
        lastLiveActivityRefreshAt = now
        liveActivityRefreshTask = Task { [weak self] in
            defer { self?.liveActivityRefreshTask = nil }
            // 失败不清空已有数字、不播报 —— 与 `BlindOrderStatusViewModel.refreshTrackStatsIfNeeded`
            // 逐字相同的理由：跑动中一次网络抖动把锁屏上的距离归零，比暂时不更新糟得多。
            guard let stats = try? await provider(orderID) else { return }
            guard let self, self.activeOrderID == orderID else { return }
            self.latestTrackStats = stats
            self.syncLiveActivity()
        }
    }

    private func clearRuntimeSession() {
        if #available(iOS 16.2, *) { RunLiveActivityController.shared.end() }
        liveActivityRefreshTask?.cancel()
        liveActivityRefreshTask = nil
        lastLiveActivityRefreshAt = nil
        latestTrackStats = nil
        liveActivityPartnerName = nil
        liveActivityTargetMeters = nil
        reconcileTask?.cancel()
        reconcileTask = nil
        reportTask?.cancel()
        reportTask = nil
        sendTask?.cancel()
        sendTask = nil
        sendGeneration &+= 1
        shouldSendLatestAfterCurrent = false
        lastSentAt = nil
        locationService?.setEscortLocationMode(.off)
        // 此前只关后台模式、不停定位：会话结束后本机一直定位到退出登录（#425）。
        // 只撤回同行会话这一份 —— 接单开关还开着、或预约页还在要时，硬件照开。
        locationService?.stopUpdating(for: .escortSession)
        motionRecorder.stop()
        setHealthState(.idle)
    }

    /// 「精确位置」关闭时申请临时精确位置（盲人端 #373，陪跑员端 #407：关着时同行位置两端都不发）。
    ///
    /// 时机照抄下面「运动与健身」的先例：**出发去会合时**先申请，系统框不在起跑那一刻抢读屏焦点。
    /// 出发阶段拿到的临时授权在 App 进后台后可能过期（那时还没开后台定位指示器），
    /// 所以进 `IN_PROGRESS` 时若仍关着再申请一次 —— 那之后开着指示器，授权整段跑步不过期（SDK 注释）。
    /// 同样只在连着云端 WS 时做，Mock 与 UI 测试不会冒出系统框。两端用途说明不同，见 `PreciseLocationPurpose`。
    private func requestTemporaryPreciseLocationIfNeeded(inProgress: Bool) {
        guard let role,
              webSocketService != nil,
              let activeOrderID,
              let locationService,
              locationService.isPreciseLocationOff else { return }
        let key = PreciseLocationRequestKey(orderID: activeOrderID, inProgress: inProgress)
        guard lastPreciseLocationRequest != key else { return }
        lastPreciseLocationRequest = key
        locationService.requestTemporaryPreciseLocation(for: role == .blind ? .escortRun : .escortVolunteer)
    }

    /// 两台手机都在**出发去会合时**就申请「运动与健身」（项目负责人 2026-09-24 拍板）：
    /// 那时离起跑还远，系统框不会在起跑那一刻抢走 VoiceOver 焦点。
    ///
    /// 只在连着云端 WS 时做 —— Mock 环境没有 WS，UI 测试因此永远不会冒出系统权限框。
    private func syncMotionRecording() {
        guard webSocketService != nil else {
            motionRecorder.stop()
            return
        }
        motionRecorder.requestAuthorizationIfNeeded()
        if sessionStatus == .inProgress, let activeOrderID {
            motionRecorder.start(orderID: activeOrderID)
        } else {
            motionRecorder.stop()
        }
    }
}
