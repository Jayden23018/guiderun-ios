import Combine
import Foundation
import OSLog
import SwiftUI
import UIKit
#if canImport(AliyunFaceAuthFacade)
import AliyunFaceAuthFacade
#endif

// MARK: - Registration Step

enum RegistrationStep: Int, CaseIterable {
    case basicInfo = 1
    case faceVerify = 3

    var title: String {
        switch self {
        case .basicInfo: return "基本信息与身份核验"
        case .faceVerify: return "活体认证"
        }
    }

    var displayIndex: Int {
        switch self {
        case .basicInfo: return 1
        case .faceVerify: return 2
        }
    }
}

// MARK: - CloudAuth MetaInfo

@MainActor
protocol CloudAuthMetaInfoProviding: Sendable {
    func collectMetaInfo(environment: APIEnvironment) async throws -> String
}

enum CloudAuthMetaInfoError: LocalizedError, Sendable {
    case sdkNotConfigured
    case sdkMetaInfoUnavailable
    case sdkMetaInfoSerializationFailed

    var errorDescription: String? {
        switch self {
        case .sdkNotConfigured:
            return "刷脸暂时用不了，请更新 App 后重试"
        case .sdkMetaInfoUnavailable, .sdkMetaInfoSerializationFailed:
            return "刷脸没打开，请重试"
        }
    }
}

@MainActor
final class CloudAuthSDKRuntime: @unchecked Sendable {
    static let shared = CloudAuthSDKRuntime(
        initializeSDK: {
            #if canImport(AliyunFaceAuthFacade)
            AliyunFaceAuthFacade.initSDK()
            #endif
        },
        versionProvider: {
            #if canImport(AliyunFaceAuthFacade)
            return AliyunFaceAuthFacade.getVersion()
            #else
            return nil
            #endif
        }
    )

    private let initializeSDK: @MainActor () -> Void
    private let versionProvider: @MainActor () -> String?
    private(set) var initializationCount = 0

    init(
        initializeSDK: @escaping @MainActor () -> Void,
        versionProvider: @escaping @MainActor () -> String?
    ) {
        self.initializeSDK = initializeSDK
        self.versionProvider = versionProvider
    }

    func initializeIfNeeded() {
        guard initializationCount == 0 else { return }
        initializeSDK()
        initializationCount = 1
    }

    var sdkVersion: String? {
        guard initializationCount > 0 else { return nil }
        return versionProvider()
    }
}

struct DefaultCloudAuthMetaInfoProvider: CloudAuthMetaInfoProviding {
    private let sdkRuntime: CloudAuthSDKRuntime

    init(sdkRuntime: CloudAuthSDKRuntime = .shared) {
        self.sdkRuntime = sdkRuntime
    }

    func collectMetaInfo(environment: APIEnvironment) async throws -> String {
        if environment.isMock {
            return #"{"platform":"ios","mock":true,"sdk":"cloud-auth-placeholder"}"#
        }
        #if canImport(AliyunFaceAuthFacade)
        sdkRuntime.initializeIfNeeded()
        let metaInfo = AliyunFaceAuthFacade.getMetaInfo()
        return try Self.serializedMetaInfo(from: metaInfo)
        #else
        throw CloudAuthMetaInfoError.sdkNotConfigured
        #endif
    }

    nonisolated static func serializedMetaInfo(from dictionary: [AnyHashable: Any]) throws -> String {
        guard !dictionary.isEmpty else {
            throw CloudAuthMetaInfoError.sdkMetaInfoUnavailable
        }
        let jsonObject = normalizedJSONObject(from: dictionary)
        guard JSONSerialization.isValidJSONObject(jsonObject) else {
            throw CloudAuthMetaInfoError.sdkMetaInfoSerializationFailed
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: jsonObject, options: [.sortedKeys])
            guard let jsonString = String(data: data, encoding: .utf8), !jsonString.isEmpty else {
                throw CloudAuthMetaInfoError.sdkMetaInfoSerializationFailed
            }
            return jsonString
        } catch let error as CloudAuthMetaInfoError {
            throw error
        } catch {
            throw CloudAuthMetaInfoError.sdkMetaInfoSerializationFailed
        }
    }

    nonisolated private static func normalizedJSONObject(from dictionary: [AnyHashable: Any]) -> [String: Any] {
        var object: [String: Any] = [:]
        for (key, value) in dictionary {
            object[String(describing: key.base)] = normalizedJSONValue(value)
        }
        return object
    }

    nonisolated private static func normalizedJSONValue(_ value: Any) -> Any {
        if let dictionary = value as? [AnyHashable: Any] {
            return normalizedJSONObject(from: dictionary)
        }
        if let dictionary = value as? NSDictionary {
            var normalized: [String: Any] = [:]
            for (key, value) in dictionary {
                normalized[String(describing: key)] = normalizedJSONValue(value)
            }
            return normalized
        }
        if let array = value as? [Any] {
            return array.map(normalizedJSONValue)
        }
        if let array = value as? NSArray {
            return array.map(normalizedJSONValue)
        }
        return value
    }
}

struct FixedCloudAuthMetaInfoProvider: CloudAuthMetaInfoProviding {
    let metaInfo: String

    func collectMetaInfo(environment: APIEnvironment) async throws -> String {
        metaInfo
    }
}

// MARK: - Native CloudAuth Verification

struct CloudAuthSDKDiagnostics: Equatable, Sendable {
    let code: Int
    let retCode: Int
    let retCodeSub: String?
    let retMessageSubPresent: Bool
    let retMessageSubLength: Int
    let sdkVersion: String?

    init(
        code: Int,
        retCode: Int,
        retCodeSub: String?,
        retMessageSub: String?,
        sdkVersion: String?
    ) {
        self.code = code
        self.retCode = retCode
        self.retCodeSub = Self.sanitizedSubcode(retCodeSub)
        self.retMessageSubPresent = retMessageSub != nil
        self.retMessageSubLength = retMessageSub?.count ?? 0
        self.sdkVersion = Self.sanitizedVersion(sdkVersion)
    }

    var debugSummary: String {
        let subcode = retCodeSub ?? "none"
        let version = sdkVersion ?? "unknown"
        return "sdkCode=\(code) retCode=\(retCode) retCodeSub=\(subcode) retMessageSubPresent=\(retMessageSubPresent) retMessageSubLength=\(retMessageSubLength) sdkVersion=\(version)"
    }

    var userFacingSubcodeSuffix: String {
        guard let retCodeSub else { return "" }
        return "（错误码 \(retCodeSub)）"
    }

    nonisolated private static func sanitizedSubcode(_ value: String?) -> String? {
        guard let normalized = value?.trimmed.uppercased(),
              !normalized.isEmpty,
              normalized.range(of: #"^(?:[A-Z][0-9]{4}|[0-9]{4})$"#, options: .regularExpression) != nil else {
            return nil
        }
        return normalized
    }

    nonisolated private static func sanitizedVersion(_ value: String?) -> String? {
        guard let normalized = value?.trimmed,
              normalized.range(of: #"^[0-9]+(?:\.[0-9]+){1,3}$"#, options: .regularExpression) != nil else {
            return nil
        }
        return normalized
    }
}

struct CloudAuthVerificationFailure: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case sdkUnavailable
        case presenterUnavailable
        case internalError
        case moduleIntegration
        case businessParameter
        case cameraUnavailable
        case duplicateFlow
        case networkError
        case deviceTimeError
        case unknown(code: Int)
    }

    let kind: Kind
    let diagnostics: CloudAuthSDKDiagnostics?

    static let sdkUnavailable = Self(kind: .sdkUnavailable, diagnostics: nil)
    static let presenterUnavailable = Self(kind: .presenterUnavailable, diagnostics: nil)
    static let internalError = Self(kind: .internalError, diagnostics: nil)
    static let networkError = Self(kind: .networkError, diagnostics: nil)
    static let deviceTimeError = Self(kind: .deviceTimeError, diagnostics: nil)

    static func unknown(code: Int) -> Self {
        Self(kind: .unknown(code: code), diagnostics: nil)
    }

    var message: String {
        let suffix = diagnostics?.userFacingSubcodeSuffix ?? ""
        switch kind {
        case .sdkUnavailable:
            return "刷脸暂时用不了，请更新 App 后重试"
        case .presenterUnavailable:
            return "无法打开活体认证页面，请稍后重试"
        case .internalError:
            return "刷脸没完成，请重新开始\(suffix)"
        case .moduleIntegration:
            return "刷脸暂时用不了，请更新 App 后重试\(suffix)"
        case .businessParameter:
            return "刷脸没完成，请重新开始\(suffix)"
        case .cameraUnavailable:
            return "无法使用相机完成活体认证，请检查相机权限后重试\(suffix)"
        case .duplicateFlow:
            return "活体认证流程重复发起，请稍后重新开始\(suffix)"
        case .networkError:
            return "活体认证网络连接失败，请检查网络后重试\(suffix)"
        case .deviceTimeError:
            return "设备时间不准确，请校准系统时间后重试\(suffix)"
        case .unknown(let code):
            return "刷脸没完成（\(code)），请重新开始\(suffix)"
        }
    }
}

enum CloudAuthVerificationOutcome: Equatable, Sendable {
    case submitted
    case cancelled
    case failed(CloudAuthVerificationFailure)
}

@MainActor
protocol CloudAuthVerifying: Sendable {
    func verify(certifyId: String, environment: APIEnvironment) async -> CloudAuthVerificationOutcome
}

struct DefaultCloudAuthVerifier: CloudAuthVerifying {
    private let sdkRuntime: CloudAuthSDKRuntime

    init(sdkRuntime: CloudAuthSDKRuntime = .shared) {
        self.sdkRuntime = sdkRuntime
    }

    func verify(certifyId: String, environment: APIEnvironment) async -> CloudAuthVerificationOutcome {
        if environment.isMock {
            return .submitted
        }

        #if canImport(AliyunFaceAuthFacade)
        guard let presenter = Self.activeViewController() else {
            return .failed(.presenterUnavailable)
        }

        sdkRuntime.initializeIfNeeded()
        let sdkVersion = sdkRuntime.sdkVersion
        return await withCheckedContinuation { continuation in
            let completionGate = CloudAuthOneShotGate()
            AliyunFaceAuthFacade.verify(
                with: certifyId,
                extParams: ["currentCtr": presenter]
            ) { response in
                guard completionGate.claim() else { return }
                let diagnostics = CloudAuthSDKDiagnostics(
                    code: Int(response.code.rawValue),
                    retCode: Int(response.retCode.rawValue),
                    retCodeSub: response.retCodeSub,
                    retMessageSub: response.retMessageSub,
                    sdkVersion: sdkVersion
                )
                Self.logDiagnostics(diagnostics)
                continuation.resume(returning: Self.outcome(for: diagnostics))
            }
        }
        #else
        return .failed(.sdkUnavailable)
        #endif
    }

    nonisolated static func outcome(forSDKCode code: Int) -> CloudAuthVerificationOutcome {
        outcome(for: CloudAuthSDKDiagnostics(
            code: code,
            retCode: code,
            retCodeSub: nil,
            retMessageSub: nil,
            sdkVersion: nil
        ))
    }

    nonisolated static func outcome(for diagnostics: CloudAuthSDKDiagnostics) -> CloudAuthVerificationOutcome {
        let subcodeFailureKind: CloudAuthVerificationFailure.Kind?
        switch diagnostics.retCodeSub {
        case "Z1014", "Z1023":
            subcodeFailureKind = .internalError
        case "I4001":
            subcodeFailureKind = .moduleIntegration
        case "Z1010", "Z1037":
            subcodeFailureKind = .businessParameter
        case "Z1001", "Z1002", "Z1020":
            subcodeFailureKind = .cameraUnavailable
        case "Z1024":
            subcodeFailureKind = .duplicateFlow
        default:
            subcodeFailureKind = nil
        }

        switch diagnostics.code {
        case 1000, 2006:
            return .submitted
        case 1003:
            return .cancelled
        case 1001:
            return .failed(CloudAuthVerificationFailure(
                kind: subcodeFailureKind ?? .internalError,
                diagnostics: diagnostics
            ))
        case 2002:
            return .failed(CloudAuthVerificationFailure(kind: .networkError, diagnostics: diagnostics))
        case 2003:
            return .failed(CloudAuthVerificationFailure(kind: .deviceTimeError, diagnostics: diagnostics))
        default:
            if let subcodeFailureKind {
                return .failed(CloudAuthVerificationFailure(kind: subcodeFailureKind, diagnostics: diagnostics))
            }
            return .failed(CloudAuthVerificationFailure(kind: .unknown(code: diagnostics.code), diagnostics: diagnostics))
        }
    }

    nonisolated private static func logDiagnostics(_ diagnostics: CloudAuthSDKDiagnostics) {
        #if DEBUG
        let logger = Logger(subsystem: "com.aidrun.ios", category: "CloudAuth")
        logger.debug("\(diagnostics.debugSummary, privacy: .public)")
        #endif
    }

    private static func activeViewController() -> UIViewController? {
        let windowScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let window = windowScenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? windowScenes.flatMap(\.windows).first
        guard let rootViewController = window?.rootViewController else { return nil }
        return topViewController(from: rootViewController)
    }

    private static func topViewController(from viewController: UIViewController) -> UIViewController {
        if let presented = viewController.presentedViewController {
            return topViewController(from: presented)
        }
        if let navigationController = viewController as? UINavigationController,
           let visible = navigationController.visibleViewController {
            return topViewController(from: visible)
        }
        if let tabBarController = viewController as? UITabBarController,
           let selected = tabBarController.selectedViewController {
            return topViewController(from: selected)
        }
        return viewController
    }
}

final class CloudAuthOneShotGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        return true
    }
}

// MARK: - Registration ViewModel

@MainActor
final class VolunteerRegistrationViewModel: ObservableObject {
    @Published var currentStep: RegistrationStep = .basicInfo
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var registrationRetryAfterSeconds: Int?

    // Step 1
    @Published var name = ""
    @Published var idCardName = ""
    @Published var idCardNumber = "" {
        didSet {
            let normalized = Self.normalizedIdCardNumber(idCardNumber)
            if normalized != idCardNumber {
                idCardNumber = normalized
            }
        }
    }
    @Published var runningExperience = ""
    @Published var hasGuidedBefore = false
    @Published var emergencyExperience = ""
    @Published private(set) var basicInfoPage: BasicInfoPage = .intro
    /// 说明页上点了「不想刷脸？改为上传身份材料」。拒绝人脸的接口要求二要素先通过，
    /// 所以那一刻还调不了：先记下，身份提交通过后由 `syncStatusAfterBasicInfoSuccess` 代他调。
    @Published private(set) var prefersAlternativeIdentityPath = false

    // Step 3
    @Published var activeCertifyId: String?
    @Published var faceVerifyMessage: String?
    @Published var isPerformingFaceVerify = false
    @Published var isPollingFaceResult = false
    @Published var canReturnToBasicInfoForIdentityEdit = false
    /// 正在提交「不同意人脸认证」。与 `isLoading` 分开：两个按钮同屏，
    /// 共用一个 loading 会让点了拒绝的人看到活体按钮转圈，以为自己点错了。
    @Published private(set) var isDecliningFaceVerify = false

    @Published private(set) var isAwaitingRegistrationCompletion = false
    @Published private(set) var isRegistrationCompleted = false

    @Published var registrationStatus: VolunteerRegistrationStatus?

    /// 已完成但尚未发布给 AppState 的注册状态，见 `applyRegistrationStatus`。
    private var pendingCompletedStatus: VolunteerRegistrationStatus?

    /// 刚拒绝人脸时要播的那句（优先用后端返回的文案）。交给 `applyRegistrationStatus` 统一播，
    /// 理由见 `declineFaceVerify` 里那段注释：两处都播会互相切断。
    private var pendingDeclineAnnouncement: String?

    /// 压住 `applyRegistrationStatus` 的「注册完成」播报，因为调用方紧接着自己要播一句。
    ///
    /// 只有一个用处：拒绝失败后要 `loadStatus` 对齐状态，而**活体已经通过**的那一支刷回来的
    /// 状态恰好是「注册已完成」，于是 `applyRegistrationStatus` 会播「注册完成，请返回首页
    /// 开启可服务状态」，紧接着 `handleDeclineFailure` 再播真正该说的那句 —— 后者把前者从
    /// 半句切断，用户先听到一句残片。而且那句残片本身还是**错的引导**：他刚才点的是拒绝人脸。
    private var suppressesCompletionAnnouncement = false

    private weak var appState: AppState?
    private var speechService: SpeechService?
    private let apiClientOverride: (any APIClientProtocol)?
    private let metaInfoProvider: any CloudAuthMetaInfoProviding
    private let cloudAuthVerifier: any CloudAuthVerifying
    private var registrationRateLimitTimer: AnyCancellable?

    static let idCardNumberRegex = #"^\d{17}[\dXx]$"#
    static let faceResultPollingIntervalNanoseconds: UInt64 = 3_000_000_000
    nonisolated static let maxFaceResultPollingAttempts = 240

    // MARK: 替代认证路径的文案
    //
    // 🚨 **这几句是对外法律文本的镜像，不是产品文案。** 用户协议 `:194` 写的是
    // 「可改用【二要素 + 人工审核】，审核较慢但等效」——所以这里只说「审核时间较长，但结果等效」，
    // **不得**编一个「1 个工作日内」之类的 SLA：后端没有这个字段，法律文本也没承诺过，
    // 客户端自己写一个就是对外口径不一致。
    //
    // 🚨 同样禁止出现「失败」「重试」——`DECLINED` 是用户依法作出的选择，不是认证没通过。
    // 后端契约用整段文字点名禁止显示成「人脸认证失败，请重试」（api_spec.yaml:4059-4064）。

    /// 后端 200 的 `data` 缺失时的兜底播报。**不是错误文案**，端点已经成功了。
    static let declineFallbackAnnouncement =
        "已为你改用身份证二要素核验加人工审核。请上传能证明本人身份的材料，等待管理员审核。"
    static let declineGenericFailureMessage = "认证方式切换失败，请稍后再试一次。"
    /// 409 之一：活体已经通过了。不能说「失败」，他其实已经认证完了。
    static let declineAlreadyVerifiedMessage = "你已完成人脸认证，无需再选择替代方式。"
    /// 409 之二：步骤位对不上，已经替他刷新。
    static let declineStepChangedMessage = "注册进度有变化，已为你刷新，请看当前页面的提示。"
    /// 400：二要素不是 APPROVED，后端已回退到 step1。
    static let declineNeedsIdVerificationMessage =
        "请先重新填写姓名和身份证号码，通过核验后才能选择替代认证方式。"

    static func normalizedIdCardNumber(_ value: String) -> String {
        String(value.filter { $0.isNumber || $0 == "X" || $0 == "x" }.prefix(18))
    }

    init(
        apiClient: (any APIClientProtocol)? = nil,
        metaInfoProvider: (any CloudAuthMetaInfoProviding)? = nil,
        cloudAuthVerifier: (any CloudAuthVerifying)? = nil
    ) {
        self.apiClientOverride = apiClient
        self.metaInfoProvider = metaInfoProvider ?? DefaultCloudAuthMetaInfoProvider()
        self.cloudAuthVerifier = cloudAuthVerifier ?? DefaultCloudAuthVerifier()
    }

    var canStartFaceVerify: Bool {
        currentStep == .faceVerify &&
            !isFaceVerifyBusy &&
            !isRegistrationRateLimited &&
            !isAwaitingRegistrationCompletion &&
            !isRegistrationCompleted
    }

    var isFaceVerifyBusy: Bool {
        isLoading || isPerformingFaceVerify || isPollingFaceResult || isDecliningFaceVerify
    }

    /// 拒绝入口的开放条件与 `canStartFaceVerify` **一致** —— 监管口径要求替代方式与人脸
    /// 「同等便捷」，能做人脸的那一刻就必须能拒绝人脸，不能比它更难够到。
    var canDeclineFaceVerify: Bool {
        canStartFaceVerify
    }

    var faceVerifyButtonTitle: String {
        activeCertifyId == nil ? "开始刷脸" : "重新开始刷脸"
    }

    var shouldPollRegistrationStatus: Bool {
        isAwaitingRegistrationCompletion && !isRegistrationCompleted
    }

    func configure(appState: AppState, speechService: SpeechService) {
        self.appState = appState
        self.speechService = speechService
    }

    // MARK: - Load Registration Status

    func loadStatus(showLoading: Bool = true) async {
        guard let appState else { return }
        if showLoading {
            isLoading = true
        }
        do {
            let status = try await activeProfileService(appState: appState).volunteerRegistrationStatus()
            applyRegistrationStatus(status)
            isLoading = false
        } catch let error as APIError {
            isLoading = false
            if error.endsSession {
                return
            }
            if showLoading {
                currentStep = .basicInfo
            }
        } catch {
            isLoading = false
            if showLoading {
                currentStep = .basicInfo
            }
        }
    }

    func pollStatusWhileNeeded() async {
        while shouldPollRegistrationStatus && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            await loadStatus(showLoading: false)
        }
    }

    func applyRegistrationStatus(_ status: VolunteerRegistrationStatus) {
        let wasCompleted = isRegistrationCompleted
        let wasAwaitingCompletion = isAwaitingRegistrationCompletion
        let previousStep = currentStep
        registrationStatus = status
        // 完成态一发布给 AppState，`isVolunteerProfileApproved` 就翻真，ContentView 的
        // `rootRoutingKey` 随之变，根路由切到志愿者首页、拆掉整个注册流。
        // - 人脸通过：要的就是这个（#768，负责人：识别完自动进首页）。在本函数末尾、播完那句之后发布。
        // - 拒绝人脸：**不能**立刻发布 —— 他还要从落地页去传身份材料，注册流一拆就够不着了。
        //   攒着，等他点「返回志愿者首页」再发布。
        if !status.isRegistrationComplete {
            appState?.updateVolunteerRegistrationStatus(status)
        } else if status.hasDeclinedFaceVerification {
            pendingCompletedStatus = status
        }
        isRegistrationCompleted = status.isRegistrationComplete
        // `wasCompleted` 必须参与这个 sticky 判断：一条过期/乱序的状态响应不能把已经完成注册的人
        // 拖回基本信息页。此前 STEP_3_FACE_VERIFY 永远到不了「已完成」（要等 STEP_4_* 或 canAcceptOrders），
        // 完成态必然经过 `isAwaitingRegistrationCompletion` 这个中间态，所以缺这一项没暴露出来；
        // 现在活体一过就直接完成，中间态可能被整个跳过，缺了它就会退回 .basicInfo。
        isAwaitingRegistrationCompletion = !isRegistrationCompleted &&
            (wasCompleted || wasAwaitingCompletion || statusIndicatesCompletedFaceVerification(status))
        currentStep = isAwaitingRegistrationCompletion ? .faceVerify : resolvedRegistrationStep(from: status)
        if currentStep != .faceVerify {
            canReturnToBasicInfoForIdentityEdit = false
        }
        // 后端把人从刷脸退回第 1 步（拒绝人脸时二要素不是 APPROVED）：要改的是身份那一屏，不是说明页。
        if previousStep == .faceVerify, currentStep == .basicInfo {
            basicInfoPage = .identity
        }
        if isRegistrationCompleted {
            faceVerifyMessage = nil
            if !wasCompleted, !suppressesCompletionAnnouncement {
                // 走替代路径的人**不能**听到「请返回首页开启可服务状态」——他 `canAcceptOrders`
                // 还是 false，回首页那个开关他打不开，照播等于指着一条走不通的路。
                if status.hasDeclinedFaceVerification {
                    speechService?.speak(pendingDeclineAnnouncement ?? Self.declineFallbackAnnouncement)
                } else {
                    speechService?.speak(VolunteerReadinessCopy.completionAnnouncement)
                }
            }
            pendingDeclineAnnouncement = nil
            // 播报先于发布：合成器是全进程一个，不随注册流销毁；首页出现时不播任何话，不会切断这一句。
            if !status.hasDeclinedFaceVerification, let appState {
                appState.updateVolunteerRegistrationStatus(status)
                pendingCompletedStatus = nil
                ensureVolunteerProfile(appState: appState)
            }
        }
    }

    /// 当前是不是走了替代认证路径。View 与文案分支都读这一个。
    var hasDeclinedFaceVerification: Bool {
        registrationStatus?.hasDeclinedFaceVerification == true
    }

    /// 替代路径落地页上的「返回志愿者首页」。人脸通过的人不经过这里，`applyRegistrationStatus` 当场发布。
    func prepareReturnToVolunteerHome() {
        guard isRegistrationCompleted, let appState else { return }

        // 这里才把完成态交给 AppState，根路由随后切到志愿者首页。
        if let pendingCompletedStatus {
            appState.updateVolunteerRegistrationStatus(pendingCompletedStatus)
            self.pendingCompletedStatus = nil
        }
        ensureVolunteerProfile(appState: appState)
    }

    /// `isVolunteerProfileApproved` 还要求有志愿者资料；刚注册完的人可能还没有，补一份本地的。
    private func ensureVolunteerProfile(appState: AppState) {
        guard appState.volunteerProfile == nil else { return }

        appState.updateVolunteerProfile(VolunteerProfileResponse(
            name: name.trimmed.isEmpty ? nil : name.trimmed,
            verificationStatus: nil,
            adminReviewStatus: nil,
            registrationStep: registrationStatus?.registrationStep ?? registrationStatus?.currentStepCode,
            canAcceptOrders: registrationStatus?.canAcceptOrders,
            isAvailable: false,
            wantsDispatch: false,
            availableTimeSlots: nil,
            acceptsGuideDog: nil,
            paceRange: nil
        ))
    }

    private func resolvedRegistrationStep(from status: VolunteerRegistrationStatus) -> RegistrationStep {
        let stepCode = (status.registrationStep ?? status.currentStepCode)?.uppercased()
        switch stepCode {
        case "STEP_1_BASIC_INFO", "STEP_2_ID_UPLOAD":
            return .basicInfo
        case "STEP_3_FACE_VERIFY":
            return .faceVerify
        case "STEP_4_TRAINING", "STEP_4_COMPLETED":
            return .faceVerify
        default:
            break
        }

        if let currentStep = status.currentStep {
            switch currentStep {
            case 1, 2:
                return .basicInfo
            case 3:
                return .faceVerify
            case 4:
                return .faceVerify
            default:
                break
            }
        }

        let faceStatus = (status.faceVerifyStatus ?? status.stepDetails?.faceVerifyStatus ?? "").uppercased()
        let idStatus = (status.idVerifyStatus ?? status.stepDetails?.idVerifyStatus ?? "").uppercased()
        if status.step3Completed == true || faceStatus == "APPROVED" || faceStatus == "PASSED" {
            return .faceVerify
        }
        if status.step1Completed == true || idStatus == "APPROVED" {
            return .faceVerify
        }
        return .basicInfo
    }

    private func statusIndicatesCompletedFaceVerification(_ status: VolunteerRegistrationStatus) -> Bool {
        let stepCode = (status.registrationStep ?? status.currentStepCode)?.uppercased()
        let faceStatus = (status.faceVerifyStatus ?? status.stepDetails?.faceVerifyStatus ?? "").uppercased()
        return stepCode == "STEP_4_TRAINING" ||
            stepCode == "STEP_4_COMPLETED" ||
            status.currentStep == 4 ||
            status.step3Completed == true ||
            faceStatus == "APPROVED" ||
            faceStatus == "PASSED"
    }

    // MARK: - Step 1

    func submitBasicInfo() async {
        if let message = basicInfoValidationMessage {
            errorMessage = message
            speechService?.speakError(message)
            return
        }
        guard let appState else { return }
        isLoading = true
        errorMessage = nil

        let request = BasicInfoRequest(
            name: name.trimmed,
            idCardName: name.trimmed,
            idCardNumber: idCardNumber.trimmed,
            runningExperience: runningExperience.trimmed.isEmpty ? nil : runningExperience.trimmed,
            hasGuidedBefore: hasGuidedBefore,
            emergencyExperience: emergencyExperience.trimmed.isEmpty ? nil : emergencyExperience.trimmed
        )

        do {
            try await activeProfileService(appState: appState).submitVolunteerBasicInfo(request)
            await syncStatusAfterBasicInfoSuccess(appState: appState)
        } catch let error as APIError {
            if error.endsSession {
                isLoading = false
                return
            }
            await handleBasicInfoSubmissionError(error)
        } catch {
            isLoading = false
            errorMessage = "提交失败，请重试"
            speechService?.speakError("提交失败，请重试")
        }
    }

    private func syncStatusAfterBasicInfoSuccess(appState: AppState) async {
        do {
            let status = try await activeProfileService(appState: appState).volunteerRegistrationStatus()
            applyRegistrationStatus(status)
        } catch {
            currentStep = .faceVerify
        }
        isLoading = false
        switch currentStep {
        case .basicInfo:
            speechService?.speak("身份信息已提交，请等待状态同步")
        case .faceVerify:
            // 说明页上选了「改为上传身份材料」：拒绝人脸的接口要求二要素先通过，现在才调得了。
            // 不先播「请开始刷脸」—— `declineFaceVerify` 自己会播一句，两句连播后一句会切断前一句。
            if prefersAlternativeIdentityPath {
                await declineFaceVerify()
                return
            }
            faceVerifyMessage = "身份核验通过，请开始刷脸"
            speechService?.speak("身份核验通过，请开始刷脸")
        }
    }

    private func handleBasicInfoSubmissionError(_ error: APIError) async {
        if handleRegistrationRateLimit(error) {
            isLoading = false
            return
        }
        let previousStep = currentStep
        let localizedMessage = error.localizedMessage
        // 一证一个志愿者（#768）、未满 18 周岁（#1010，不刷新状态、不让人核对证件）：回到身份证号那一屏，原因写在那一屏上。
        if case .serverError(let response) = error, [.idCardAlreadyRegistered, .underageNotAllowed].contains(response.errorCode) {
            isLoading = false
            basicInfoPage = .identity
            errorMessage = localizedMessage
            speechService?.speakError(localizedMessage)
            return
        }
        if shouldRefreshRegistrationStatus(after: error), let appState {
            do {
                let status = try await activeProfileService(appState: appState).volunteerRegistrationStatus()
                applyRegistrationStatus(status)
                isLoading = false
                if currentStep != previousStep {
                    let message = "已同步注册进度，请继续完成\(currentStep.title)"
                    errorMessage = message
                    speechService?.speak(message)
                    return
                }
            } catch {
                // Fall through to the original backend error.
            }
        }

        isLoading = false
        errorMessage = localizedMessage
        speechService?.speakError(localizedMessage)
    }

    private func shouldRefreshRegistrationStatus(after error: APIError) -> Bool {
        guard case .serverError(let response) = error else {
            return false
        }
        let normalizedMessage = response.message.uppercased()
        return normalizedMessage.contains("CURRENT STEP") ||
            normalizedMessage.contains("当前步骤") ||
            normalizedMessage.contains("STEP_")
    }

    func refreshStatus() {
        Task { await loadStatus(showLoading: false) }
    }

    // MARK: - Step 3

    func startFaceVerify() async {
        guard canStartFaceVerify, let appState else { return }
        isLoading = true
        errorMessage = nil
        faceVerifyMessage = nil
        canReturnToBasicInfoForIdentityEdit = false

        do {
            let metaInfo = try await metaInfoProvider.collectMetaInfo(environment: appState.currentEnvironment)
            let request = FaceVerifyInitRequest(metaInfo: metaInfo)
            let response = try await activeProfileService(appState: appState).initFaceVerify(request)
            isLoading = false
            await handleFaceVerifyInitResponse(response, environment: appState.currentEnvironment)
        } catch let error as CloudAuthMetaInfoError {
            isLoading = false
            let message = error.localizedDescription
            errorMessage = message
            speechService?.speakError(message)
        } catch let error as APIError {
            isLoading = false
            if error.endsSession {
                return
            }
            if handleRegistrationRateLimit(error) {
                return
            }
            if isIdentityInfoError(error) {
                await handleFaceVerifyIdentityInfoError(error.localizedMessage)
                return
            }
            errorMessage = error.localizedMessage
            speechService?.speakError(error.localizedMessage)
        } catch {
            isLoading = false
            errorMessage = "活体认证发起失败，请重试"
            speechService?.speakError("活体认证发起失败，请重试")
        }
    }

    private func handleFaceVerifyInitResponse(
        _ response: FaceVerifyInitResponse,
        environment: APIEnvironment
    ) async {
        if response.isError {
            let message = response.message ?? "活体认证发起失败，请重试"
            if isIdentityInfoMessage(message) {
                await handleFaceVerifyIdentityInfoError(message)
                return
            }
            errorMessage = message
            speechService?.speakError(message)
            return
        }
        guard response.isPending,
              let certifyId = response.certifyId?.trimmed,
              !certifyId.isEmpty else {
            let message = response.message ?? "刷脸暂时用不了，请稍后重试"
            errorMessage = message
            speechService?.speakError(message)
            return
        }

        activeCertifyId = certifyId
        canReturnToBasicInfoForIdentityEdit = false
        faceVerifyMessage = response.message ?? "正在打开刷脸页面"
        speechService?.speak(faceVerifyMessage ?? "活体认证已发起")

        isPerformingFaceVerify = true
        let outcome = await cloudAuthVerifier.verify(certifyId: certifyId, environment: environment)
        isPerformingFaceVerify = false
        await handleCloudAuthVerificationOutcome(outcome)
    }

    private func handleCloudAuthVerificationOutcome(_ outcome: CloudAuthVerificationOutcome) async {
        switch outcome {
        case .submitted:
            faceVerifyMessage = "动作活体已提交，正在查询认证结果"
            errorMessage = nil
            await pollFaceVerifyResultUntilFinished()
        case .cancelled:
            activeCertifyId = nil
            faceVerifyMessage = nil
            errorMessage = "已取消活体认证，可重新开始"
            speechService?.speak("已取消活体认证，可重新开始")
        case .failed(let failure):
            activeCertifyId = nil
            faceVerifyMessage = nil
            errorMessage = failure.message
            speechService?.speakError(failure.message)
        }
    }

    private func handleFaceVerifyIdentityInfoError(_ message: String) async {
        activeCertifyId = nil
        faceVerifyMessage = nil

        if let appState {
            do {
                let status = try await activeProfileService(appState: appState).volunteerRegistrationStatus()
                applyRegistrationStatus(status)
            } catch {
                // Keep the user on the current screen and expose the manual edit path.
            }
        }

        if currentStep == .faceVerify {
            canReturnToBasicInfoForIdentityEdit = true
            errorMessage = message
            speechService?.speakError(message)
        } else {
            canReturnToBasicInfoForIdentityEdit = false
            errorMessage = "请修改身份信息后重新提交"
            speechService?.speakError("请修改身份信息后重新提交")
        }
    }

    private func isIdentityInfoError(_ error: APIError) -> Bool {
        guard case .serverError(let response) = error else {
            return false
        }
        return isIdentityInfoMessage("\(response.code) \(response.message)")
    }

    private func isIdentityInfoMessage(_ message: String) -> Bool {
        let normalizedMessage = message.uppercased()
        return normalizedMessage.contains("身份信息") ||
            normalizedMessage.contains("身份证") ||
            normalizedMessage.contains("IDCARD") ||
            normalizedMessage.contains("ID_CARD") ||
            normalizedMessage.contains("ID_INFO") ||
            normalizedMessage.contains("IDENTITY")
    }

    // MARK: - Step 3: 拒绝人脸，转替代认证路径

    /// 《人脸识别技术应用安全管理办法》第十条：个人不同意人脸验证的，应当提供其他合理、便捷的方式。
    /// 三处对外法律文本（隐私政策 `:64`、用户协议 `:62` / `:194`）都承诺了这条路径存在。
    ///
    /// 端点幂等、且**可逆** —— 拒绝之后再调 `/face-verify/init` 后端照常放行，
    /// 所以这里不设二次确认：本仓库的二次确认留给不可逆操作，而监管口径明确要求
    /// 替代通道「不得设置明显更多的步骤」。后果写在按钮上方的正文里，点之前就会被读到。
    func declineFaceVerify() async {
        guard let appState, !isDecliningFaceVerify else { return }
        isDecliningFaceVerify = true
        errorMessage = nil
        faceVerifyMessage = nil
        canReturnToBasicInfoForIdentityEdit = false

        do {
            let message = try await activeProfileService(appState: appState).declineFaceVerify()
            isDecliningFaceVerify = false
            // 🚨 **这里不能直接 speak。** 下一行的 `loadStatus` 会走到 `applyRegistrationStatus`，
            // 那里在「注册完成」时也会播一句 —— 合成器全进程只有一个且 `speak` 先 `stopSpeaking`，
            // 后说的会把先说的**从半句切断**。所以把文案交给那一处统一播，全流程只有一个播报点。
            // 后端那句是给客户端直接朗读的；拿不到（data 为 null）**不是失败**，用本地兜底。
            pendingDeclineAnnouncement =
                message?.trimmed.isEmpty == false ? message : Self.declineFallbackAnnouncement
            // 状态要重新拉：DECLINED + registrationCompleted=true 才会把用户放出注册引导。
            await loadStatus(showLoading: false)
        } catch let error as APIError {
            isDecliningFaceVerify = false
            if error.endsSession {
                return
            }
            if handleRegistrationRateLimit(error) {
                return
            }
            await handleDeclineFailure(error)
        } catch {
            isDecliningFaceVerify = false
            errorMessage = Self.declineGenericFailureMessage
            speechService?.speakError(Self.declineGenericFailureMessage)
        }
    }

    /// 三种情形的分流。
    ///
    /// ⚠️ **按 `errorCode` 分，不按 HTTP 状态码** —— `APIError.serverError` 只带 `code` + `message`，
    /// 根本没有状态码（`APIClient.swift:74`）。契约上 `REGISTRATION_STEP_INVALID` 恒为 409、
    /// `ID_INFO_INVALID` 恒为 400，两个码与两种状态码在本端点上是一一对应的，够用。
    ///
    /// ⚠️ **不要复用 `ErrorCode.localizedMessage`**：`registrationStepInvalid` 那句是
    /// 「注册步骤不正确，请重新开始。」，对这两个子情形都是错的（用户不该重新开始），
    /// 且那句还服务着别的端点，不能就地改。
    ///
    /// ⚠️ 也**不要**走 `isIdentityInfoError` —— 那个对 message 做中文模糊匹配，
    /// decline 的两句 409 文案里没有那些词，会误判成「去改身份证」。
    private func handleDeclineFailure(_ error: APIError) async {
        guard case .serverError(let response) = error else {
            errorMessage = error.localizedMessage
            speechService?.speakError(error.localizedMessage)
            return
        }

        switch response.errorCode {
        case .idInfoInvalid:
            // 400：二要素不是 APPROVED。后端**已经**把步骤位回退到 STEP_1_BASIC_INFO，
            // 所以刷新状态就会把界面带回基本信息页 —— 这一条必须真的跳回去，不能只播一句。
            await refreshStatusWithoutAnnouncing()
            activeCertifyId = nil
            canReturnToBasicInfoForIdentityEdit = false
            errorMessage = Self.declineNeedsIdVerificationMessage
            speechService?.speakError(Self.declineNeedsIdVerificationMessage)

        case .registrationStepInvalid:
            // 409：两个子情形共用这一个码，靠刷新后的状态区分。
            await refreshStatusWithoutAnnouncing()
            let message = registrationStatus?.isFaceVerificationApproved == true
                ? Self.declineAlreadyVerifiedMessage
                : Self.declineStepChangedMessage
            errorMessage = message
            speechService?.speakError(message)

        default:
            errorMessage = error.localizedMessage
            speechService?.speakError(error.localizedMessage)
        }
    }

    /// 对齐状态但**不让它自己播报** —— 调用方紧接着要播真正该说的那句。
    ///
    /// 「活体已通过」那一支刷回来的正是「注册已完成」，不压住的话
    /// `applyRegistrationStatus` 会先播一句「注册完成，请返回首页开启可服务状态」，
    /// 随即被下一句 `speakError` 从半句切断（合成器全进程一个，`speak` 先 `stopSpeaking`）。
    private func refreshStatusWithoutAnnouncing() async {
        suppressesCompletionAnnouncement = true
        await loadStatus(showLoading: false)
        suppressesCompletionAnnouncement = false
    }

    func returnToBasicInfoForIdentityEdit() {
        currentStep = .basicInfo
        basicInfoPage = .identity
        activeCertifyId = nil
        faceVerifyMessage = nil
        errorMessage = nil
        isAwaitingRegistrationCompletion = false
        isRegistrationCompleted = false
        pendingCompletedStatus = nil
        pendingDeclineAnnouncement = nil
        canReturnToBasicInfoForIdentityEdit = false
        speechService?.speak("请修改姓名和身份证号码后重新提交")
    }

    /// 从替代路径回到人脸路径。后端明确允许（`DECLINED` 之后再调 `/init` 照常放行、不锁死）。
    ///
    /// **只把界面带回活体页，不自动发起认证** —— 一个叫「改用人脸认证」的按钮直接拉起
    /// 阿里云活体 SDK 是突袭，对读屏用户尤其如此。让他到那一页读完说明再自己按「开始刷脸」。
    ///
    /// 这个入口是**静态可达**的，不做弹窗、不做提示角标：GB/T 41819-2022 把「频繁提示以获取
    /// 人脸同意」列为反面做法（举例 48 小时内超过 1 次）。允许回头 ≠ 应当劝返。
    func returnToFaceVerification() {
        // 服务端此刻仍是 DECLINED，所以这里要就地放开完成态，否则 `canStartFaceVerify`
        // 里那条 `!isRegistrationCompleted` 会把他挡在门外，按钮点了没反应。
        isRegistrationCompleted = false
        isAwaitingRegistrationCompletion = false
        pendingCompletedStatus = nil
        pendingDeclineAnnouncement = nil
        currentStep = .faceVerify
        activeCertifyId = nil
        faceVerifyMessage = nil
        errorMessage = nil
        speechService?.speak("已回到人脸认证页面，你可以按开始刷脸。")
    }

    func pollFaceVerifyResultUntilFinished(maxAttempts: Int = maxFaceResultPollingAttempts) async {
        guard activeCertifyId != nil, !isPollingFaceResult else { return }
        isPollingFaceResult = true
        defer { isPollingFaceResult = false }

        for attempt in 0..<maxAttempts {
            guard !Task.isCancelled else { return }
            let finished = await pollFaceVerifyResultOnce()
            if finished {
                return
            }
            if attempt < maxAttempts - 1 {
                try? await Task.sleep(nanoseconds: Self.faceResultPollingIntervalNanoseconds)
            }
        }
        activeCertifyId = nil
        errorMessage = "活体认证结果查询超时，请重新发起认证"
        speechService?.speakError("活体认证结果查询超时，请重新发起认证")
    }

    @discardableResult
    func pollFaceVerifyResultOnce() async -> Bool {
        guard let appState, let certifyId = activeCertifyId else { return true }
        do {
            let request = FaceVerifyResultRequest(certifyId: certifyId)
            let response = try await activeProfileService(appState: appState).faceVerifyResult(request)
            return await handleFaceVerifyResult(response)
        } catch let error as APIError {
            if error.endsSession {
                return true
            }
            // 409 `ID_CARD_ALREADY_REGISTERED`（后端 #1098）：后端允许一条例外路径（占号的那个账号注销后再轮询即可通过），
            // 但负责人定的主路径是「用原账号登录」。所以这里仍放掉 certifyId，不留「查询活体认证结果」按钮反复撞 409；
            // 走例外路径的人重新刷脸即可。
            if error.errorCode == .idCardAlreadyRegistered {
                activeCertifyId = nil
                faceVerifyMessage = nil
            }
            errorMessage = error.localizedMessage
            speechService?.speakError(error.localizedMessage)
            return true
        } catch {
            errorMessage = "活体认证结果查询失败，请重试"
            speechService?.speakError("活体认证结果查询失败，请重试")
            return true
        }
    }

    private func handleFaceVerifyResult(_ response: FaceVerifyResponse) async -> Bool {
        if response.isPassed {
            activeCertifyId = nil
            isAwaitingRegistrationCompletion = true
            faceVerifyMessage = VolunteerReadinessCopy.awaitingCompletion
            currentStep = .faceVerify
            speechService?.speak(faceVerifyMessage ?? "活体认证通过")
            await loadStatus(showLoading: false)
            return true
        }
        if response.isPending {
            faceVerifyMessage = response.message ?? "活体认证结果处理中，请稍候"
            return false
        }
        if response.isRejected {
            activeCertifyId = nil
            faceVerifyMessage = nil
            let message = response.message ?? "活体认证未通过，请重新发起认证"
            errorMessage = message
            speechService?.speakError(message)
            return true
        }
        if response.isError {
            activeCertifyId = nil
            faceVerifyMessage = nil
            let message = response.message ?? "活体认证结果异常，请重新发起认证"
            errorMessage = message
            speechService?.speakError(message)
            return true
        }

        activeCertifyId = nil
        let message = response.message ?? "活体认证未通过，请重新发起认证"
        errorMessage = message
        speechService?.speakError(message)
        return true
    }

    @discardableResult
    private func handleRegistrationRateLimit(_ error: APIError) -> Bool {
        // 后端 429 只发 message + retryAfterSeconds（`GlobalExceptionHandler.handleRateLimitException`），
        // 不区分限流桶，所以注册流里的 429 一律按注册限流处理。
        guard case .rateLimited(let info) = error else {
            return false
        }
        let message = error.localizedMessage
        errorMessage = message
        speechService?.speakError(message)
        guard let seconds = info.retryAfterSeconds, seconds > 0 else { return true }
        startRegistrationRateLimitCountdown(seconds: seconds)
        return true
    }

    private func startRegistrationRateLimitCountdown(seconds: Int) {
        registrationRateLimitTimer?.cancel()
        registrationRetryAfterSeconds = seconds
        registrationRateLimitTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                guard let current = self.registrationRetryAfterSeconds, current > 1 else {
                    self.registrationRetryAfterSeconds = nil
                    self.registrationRateLimitTimer?.cancel()
                    self.registrationRateLimitTimer = nil
                    self.speechService?.speak("现在可以重新提交注册操作")
                    return
                }
                self.registrationRetryAfterSeconds = current - 1
            }
    }

    /// 注入口仍收 `APIClientProtocol`（`init(apiClient:)` 没变）：用例注入的桩实现的就是它，
    /// 迁到 service 层不该逼 30 多个用例跟着换类型。service 在这里就地架在那个桩上。
    private func activeProfileService(appState: AppState) -> any ProfileServing {
        ProfileService(transport: appState.apiClient(overriddenBy: apiClientOverride))
    }
}

// MARK: - Basic Info Validation & Pages
//
// 与类本体同一文件的 extension：`private(set)` 的写入照常可见，只是不再撑长类体（SwiftLint 棘轮）。
extension VolunteerRegistrationViewModel {
    var canSubmitBasicInfo: Bool {
        basicInfoValidationMessage == nil && !isLoading && !isRegistrationRateLimited
    }

    var isRegistrationRateLimited: Bool {
        (registrationRetryAfterSeconds ?? 0) > 0
    }

    var registrationRateLimitMessage: String? {
        guard let seconds = registrationRetryAfterSeconds, seconds > 0 else { return nil }
        return "注册操作过于频繁，请在\(seconds)秒后重试。"
    }

    var basicInfoValidationMessage: String? {
        if name.trimmed.isEmpty {
            return "请填写姓名"
        }
        return identityInfoValidationMessage
    }

    var identityInfoValidationMessage: String? {
        if idCardNumber.trimmed.range(of: Self.idCardNumberRegex, options: .regularExpression) == nil {
            return "请输入18位有效身份证号码"
        }
        return nil
    }

    // MARK: - Basic Info Pages

    func startIdentityEntry(prefersAlternativePath: Bool) {
        prefersAlternativeIdentityPath = prefersAlternativePath
        errorMessage = nil
        basicInfoPage = .identity
    }

    func advanceToExperiencePage() {
        guard identityPageMissingFields.isEmpty else { return }
        errorMessage = nil
        basicInfoPage = .experience
    }

    func returnToIdentityPage() {
        errorMessage = nil
        basicInfoPage = .identity
    }
}

// MARK: - Registration Flow View

struct VolunteerRegistrationFlowView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var speechService: SpeechService
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = VolunteerRegistrationViewModel()
    @StateObject private var progressViewModel = VolunteerReadinessProgressViewModel()
    /// 身份证号 + 人脸的**单独同意**（PIPL 第 29 条）：提交按钮上方的勾选框，默认不勾（#769）。
    /// 这一步提交成功后下一屏就是活体认证，所以在这里一并说人脸，不能等到那时才说。
    @State private var identityConsentChecked = false
    /// 没勾就点了提交时的提示（屏幕上一行字 + 朗读）。
    @State private var consentDeclinedNotice: String?
    /// 拒绝人脸那个按钮的高度（88，随字号放大）——
    /// 替代通道的可点面积不能比人脸那条小，字号调大时也要一起长。
    @ScaledMetric(relativeTo: .largeTitle) private var declineButtonHeight: CGFloat = 88

    var body: some View {
        VStack(spacing: 0) {
            // 结束页下面是五步进度，顶上再画「三步」就对不上了；说明页还没开始走步骤，也不画。
            if let stepNumber = viewModel.visibleStepNumber {
                RegistrationStepHeader(
                    stepNumber: stepNumber,
                    onBack: viewModel.isOnExperiencePage ? { viewModel.returnToIdentityPage() } : nil,
                    onSkip: viewModel.isOnExperiencePage ? { handleBasicInfoSubmitTapped() } : nil,
                    // 只在提交中锁住；限流倒计时期间仍能回上一步改身份证号，回去不发请求。
                    isBusy: viewModel.isLoading
                )
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if viewModel.isRegistrationCompleted {
                        completionStep
                    } else {
                        switch viewModel.currentStep {
                        case .basicInfo:
                            VolunteerRegistrationBasicInfoContent(viewModel: viewModel)
                        case .faceVerify:
                            faceVerifyStep
                        }
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(AppFonts.body())
                            .foregroundColor(AppColors.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(errorMessage)
                    }
                    if let message = viewModel.registrationRateLimitMessage {
                        Text(message)
                            .font(AppFonts.body())
                            .foregroundColor(AppColors.destructive)
                            .accessibilityLabel(message)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 20)
            }

            if !viewModel.isRegistrationCompleted, viewModel.currentStep == .basicInfo {
                VolunteerRegistrationBasicInfoBottomBar(
                    viewModel: viewModel,
                    identityConsentChecked: $identityConsentChecked,
                    consentNotice: consentDeclinedNotice,
                    onSubmit: handleBasicInfoSubmitTapped
                )
            }
        }
        .background(viewModel.isRegistrationCompleted ? AppColors.background : Color.registrationPageBackground)
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        // 经历那一屏的系统返回会直接离开注册、丢掉第 1 步刚填的内容；那一屏只给页内「上一步」。
        .navigationBarBackButtonHidden(viewModel.isOnExperiencePage)
        .toolbar {
            // 经历那一屏是多行输入，回车只换行；不给这一枚，键盘收不起来，底部「下一步」一直被压着。
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                    )
                }
                .accessibilityLabel("收起键盘")
            }
        }
        .onChange(of: pageKey) { _ in
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
        .task {
            viewModel.configure(appState: appState, speechService: speechService)
            await viewModel.loadStatus()
        }
        .task(id: viewModel.shouldPollRegistrationStatus) {
            guard viewModel.shouldPollRegistrationStatus else { return }
            await viewModel.pollStatusWhileNeeded()
        }
        // 同一账号同意过就保持勾上：那是他之前明确作出的同意，不是替他默认勾选。
        .onAppear {
            if hasConsentedToIdentity { identityConsentChecked = true }
        }
        .onChange(of: identityConsentChecked) { checked in
            if checked { consentDeclinedNotice = nil }
        }
    }

    // MARK: - Sensitive Consent

    private var consentStore: PrivacyConsentStore {
        PrivacyConsentStore(persistence: appState.persistence)
    }

    /// 同意按**人**记；拿不到 userId 时用恒不命中的 scope，宁可多问一次。
    private var consentScope: PrivacyConsentScope {
        guard let userId = appState.userId else { return .user("unknown") }
        return .user(String(userId))
    }

    /// 提交按钮（含「跳过」）的唯一入口：**没勾同意就不发请求**，并当场说清要勾哪一项。
    private func handleBasicInfoSubmitTapped() {
        guard identityConsentChecked else {
            let purpose = PrivacyConsentPurpose.volunteerIdentity
            let notice = "请先勾选「我已阅读并同意《\(purpose.checkboxDocumentTitle ?? purpose.title)》」，再提交。"
            consentDeclinedNotice = notice
            speechService.speak(notice)
            return
        }
        consentDeclinedNotice = nil
        // 同意先落盘再发请求：一次网络失败不该让用户再勾一遍。
        consentStore.recordConsent(to: .volunteerIdentity, scope: consentScope)
        Task { await viewModel.submitBasicInfo() }
    }

    // MARK: - Step 1（界面上拆成说明页 + 第 1、2 步，见 `VolunteerRegistrationBasicInfoPages.swift`）

    private var navigationTitleText: String {
        guard let stepNumber = viewModel.visibleStepNumber else { return "陪跑员注册" }
        return "第 \(stepNumber) 步，共 \(RegistrationScreenMetrics.totalSteps) 步"
    }

    /// 换屏的标志。换屏时让读屏从页首重新读，不然焦点停在上一屏已经消失的按钮上。
    private var pageKey: String {
        "\(viewModel.isRegistrationCompleted)-\(viewModel.currentStep.rawValue)-\(String(describing: viewModel.basicInfoPage))"
    }

    /// 本账号在本机是否同意过。同意过就把勾选框初始化为已勾。
    private var hasConsentedToIdentity: Bool {
        consentStore.hasConsented(to: .volunteerIdentity, scope: consentScope)
    }

    // MARK: - Step 3

    /// 按钮不像前两屏那样钉在底部：下面紧跟着「不同意人脸认证」那枚整行按钮，
    /// 监管要求它与刷脸按钮同屏、同尺寸（见 `declineFaceVerifySection`），两枚要挨在一起。
    private var faceVerifyStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            VolunteerFaceVerifyTipsContent()

            if let faceVerifyMessage = viewModel.faceVerifyMessage,
               !viewModel.isAwaitingRegistrationCompletion {
                Text(faceVerifyMessage)
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.textPrimary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.registrationCardBackground)
                    .cornerRadius(8)
                    .accessibilityLabel(faceVerifyMessage)
            }

            // 正在进行的这一轮消息优先：重新认证的过程中不再显示上一轮的结果。
            if viewModel.faceVerifyMessage == nil,
               !viewModel.isAwaitingRegistrationCompletion,
               let rejection = viewModel.registrationStatus?.faceRejectionNotice {
                RegistrationRejectionNotice(text: rejection, identifier: "volunteerFaceRejectionNotice")
            }

            if viewModel.isAwaitingRegistrationCompletion {
                Text(VolunteerReadinessCopy.awaitingCompletion)
                    .font(AppFonts.body())
                    .foregroundColor(AppColors.textPrimary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.registrationCardBackground)
                    .cornerRadius(8)
                    .accessibilityLabel(VolunteerReadinessCopy.awaitingCompletion)
                    .accessibilityAddTraits(.updatesFrequently)

                ProgressView("正在同步注册状态...")
                    .accessibilityLabel("正在同步注册状态")

                Button("刷新注册状态") {
                    viewModel.refreshStatus()
                }
                .buttonStyle(TextButtonStyle(alignment: .center))
                .accessibilityLabel("刷新注册状态")
                .accessibilityHint("重新查询陪跑员注册是否完成")
            } else {
                PrimaryButton(viewModel.faceVerifyButtonTitle, isLoading: viewModel.isLoading || viewModel.isPerformingFaceVerify) {
                    Task { await viewModel.startFaceVerify() }
                }
                .disabled(!viewModel.canStartFaceVerify)
                .accessibilityLabel(viewModel.faceVerifyButtonTitle)
                .accessibilityHint("打开刷脸页面，按提示做完动作后会自动查结果")
                .accessibilityIdentifier("volunteerFaceVerifyStartButton")

                // 定稿这里写「刷脸前会先请你同意」，但同意层其实在第 2 步提交前就弹过了，照实写。
                RegistrationBottomHint(
                    text: "点开始后会打开刷脸页面，按提示做完动作后会自动查结果",
                    identifier: "volunteerFaceVerifyStartHint"
                )
                .accessibilityHidden(true)

                if viewModel.canReturnToBasicInfoForIdentityEdit {
                    Button("返回修改身份信息") {
                        viewModel.returnToBasicInfoForIdentityEdit()
                    }
                    .buttonStyle(TextButtonStyle(alignment: .center))
                    .accessibilityLabel("返回修改身份信息")
                    .accessibilityHint("返回基本信息页面修改姓名和身份证号码")
                }

                if viewModel.activeCertifyId != nil {
                    Button("查询活体认证结果") {
                        Task { await viewModel.pollFaceVerifyResultUntilFinished() }
                    }
                    .buttonStyle(TextButtonStyle(alignment: .center))
                    .disabled(viewModel.isPollingFaceResult)
                    .accessibilityLabel("查询活体认证结果")
                }

                if viewModel.isPollingFaceResult {
                    ProgressView("正在查询活体认证结果...")
                        .accessibilityLabel("正在查询活体认证结果")
                }

                declineFaceVerifySection
            }
        }
    }

    /// 「不同意人脸认证」——《人脸识别技术应用安全管理办法》第十条要求的替代通道入口。
    ///
    /// 三条形态约束都不是可选的（依据见
    /// `docs/research/face-verify-decline-alternative-path-ux-20260908.md`）：
    /// 1. **与主按钮同屏、同尺寸、整行铺满**。监管解读点名的反面做法就是
    ///    「灰色小字 / 藏在客服二级菜单」，而对低视力用户来说做小的出口等于没有出口。
    ///    样式与 `ConsentDisclosureView` 那对同意/拒绝按钮保持一致。
    /// 2. **后果写在按钮上方**，点之前就会被 VoiceOver 读到 —— 替代二次确认弹窗，
    ///    既保证知情又不给替代通道加步骤。
    /// 3. **不编 SLA**。只说「审核时间较长，但结果等效」，与用户协议 `:194` 逐字一致。
    private var declineFaceVerifySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()

            Text("不想做人脸认证？你可以改用「身份证二要素核验 + 人工审核」。选择后需要上传能证明本人身份的材料，由管理员人工审核。该方式审核时间较长，但结果等效。")
                .font(AppFonts.body())
                .foregroundColor(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task { await viewModel.declineFaceVerify() }
            } label: {
                Text(viewModel.isDecliningFaceVerify ? "正在切换认证方式..." : "不同意人脸认证，改用其他方式")
                    .font(AppFonts.title())
                    .foregroundColor(AppColors.primary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: declineButtonHeight)
                    .background(AppColors.secondaryBackground)
                    .cornerRadius(16)
            }
            .disabled(!viewModel.canDeclineFaceVerify)
            .opacity(viewModel.canDeclineFaceVerify ? 1 : 0.45)
            .accessibilityLabel("不同意人脸认证，改用其他方式")
            .accessibilityHint("改用身份证二要素核验加人工审核，审核时间较长但结果等效")
            .accessibilityIdentifier("volunteerFaceVerifyDeclineButton")
        }
    }

    @ViewBuilder
    private var completionStep: some View {
        if viewModel.hasDeclinedFaceVerification {
            declinedCompletionStep
        } else {
            faceVerifiedCompletionStep
        }
    }

    /// 活体通过后，完成态已经交给 AppState，根路由马上切到志愿者首页（#768）。
    /// 这一屏只在切换前的一瞬可见，不放按钮；接单前还差什么在首页「查看接单前进度」里看。
    private var faceVerifiedCompletionStep: some View {
        ProgressView("正在进入首页")
            .font(AppFonts.body())
            .foregroundColor(AppColors.textPrimary)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("正在进入首页")
    }

    /// 走了替代认证路径的落地屏。
    ///
    /// 与上面那屏的两处硬性差别，**都不是措辞偏好**：
    /// - 图标**不是绿勾**。绿勾在本 App 里等于「这件事办完了」，而他还差人工审核那一步。
    /// - 一个字都不能提「返回首页开启可服务状态」。他 `canAcceptOrders` 仍是 false，
    ///   那个开关他打不开 —— 照抄上面那屏等于指着一条走不通的路。主操作是**去传材料**。
    private var declinedCompletionStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.text.rectangle")
                .font(.system(size: 56))
                .foregroundColor(AppColors.primary)
                .accessibilityHidden(true)

            Text("已选择替代认证方式")
                .font(.title3.bold())
                .foregroundColor(AppColors.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("volunteerFaceVerifyDeclined")

            Text("接下来请上传能证明本人身份的材料，由管理员人工审核。该方式审核时间较长，但结果等效。")
                .font(AppFonts.body())
                .foregroundColor(AppColors.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            // 这里不给每步的跳转：去处就是下面那枚「去上传身份材料」。
            if progressViewModel.hasLoaded {
                VolunteerReadinessStepList(steps: progressViewModel.progress.steps, showsDestinations: false)
            }

            NavigationLink {
                // 必须显式传 true：此刻 `applyRegistrationStatus` 还没把完成态发布给 AppState
                // （发布会翻 `isVolunteerProfileApproved`，根路由当场拆掉整个注册流），
                // 上传页自动判定会读到拒绝前的旧快照，把整页文案显示成「资质证书」——
                // 而他手上根本没有资质证书。这是唯一需要覆盖的入口。
                VolunteerCertificateUploadView(forcesAlternativeIdentityPath: true)
            } label: {
                Text("去上传身份材料")
                    .font(AppFonts.title())
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: declineButtonHeight)
                    .background(AppColors.primary)
                    .cornerRadius(16)
            }
            .accessibilityLabel("去上传身份材料")
            .accessibilityHint("上传能证明本人身份的材料，等待管理员人工审核")
            .accessibilityIdentifier("volunteerDeclinedUploadEntry")

            Button("返回首页") {
                viewModel.prepareReturnToVolunteerHome()
                dismiss()
            }
            .buttonStyle(TextButtonStyle(alignment: .center))
            .accessibilityLabel("返回首页")
            .accessibilityHint("材料审核通过后才能接单")

            Divider()

            // 静态入口，**不是提示也不是劝返**：GB/T 41819-2022 把「频繁提示以获取人脸同意」
            // 列为反面做法。后端允许改主意（幂等、不锁死），所以这条路要留着，但由用户自己来找。
            Button("改用人脸认证") {
                viewModel.returnToFaceVerification()
            }
            .buttonStyle(TextButtonStyle(alignment: .center))
            .accessibilityLabel("改用人脸认证")
            .accessibilityHint("回到活体认证页面，人脸认证通过后无需等待人工审核")
            .accessibilityIdentifier("volunteerReturnToFaceVerifyButton")
        }
        .frame(maxWidth: .infinity)
        .padding()
        .accessibilityElement(children: .contain)
        .onAppear { progressViewModel.reloadIfConfigured() }
        .task { await progressViewModel.configureAndLoad(
            appState: appState,
            speechService: speechService,
            registration: viewModel.registrationStatus,
            announces: false
        ) }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        VolunteerRegistrationFlowView()
            .environmentObject(AppState())
            .environmentObject(SpeechService())
    }
}
#endif
