import AudioToolbox
import AVFoundation
import Combine
import Foundation
import OSLog
import Speech
import UIKit

// MARK: - Speech Input Service

/// iOS Speech framework wrapper for text-field dictation only.
/// It is intentionally not used for time parsing or global assistant behavior.
@MainActor
final class SpeechInputService: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var activeField: SpeechInputField?
    @Published private(set) var lastStopReason: SpeechInputStopReason?
    @Published var errorMessage: String?
    @Published private(set) var audioSessionDiagnosticMessage: String?
    /// 语音链路在**启动阶段**就失败过：授权被拒或 recognizer 不可用。
    ///
    /// 供调用方跳过重试循环用。`VoiceOrderWizard` 没有这条信息时只能把「麦克风从来没打开过」
    /// 当成「这次没听清」，于是连问三轮「我再问一次」才降级——对听不见屏幕的人是三轮无意义的等待。
    /// 一旦真的起听成功即复位（授权可能刚被补授）。
    @Published private(set) var isSpeechPathUnavailable = false

    // recognizer 照旧在启动时建：第一次开麦要读它的 `isAvailable`，刚建出来就读是否可靠没核实过。
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    // 音频引擎第一次开麦才建：这个服务是 App 的 `@StateObject`，在首帧之前就构造。
    private lazy var audioEngine: AVAudioEngine = {
        let engine = AVAudioEngine()
        isAudioEngineCreated = true
        return engine
    }()
    /// 停止路径只在引擎建过之后才碰它，免得一次停止反而把引擎建出来。
    private var isAudioEngineCreated = false
    private let audioSession: any SpeechAudioSessionManaging
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AidRun", category: "SpeechInput")
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionStartTask: Task<Void, Never>?
    private var recognitionSessionID = UUID()
    private var silenceMonitorTask: Task<Void, Never>?
    private var maxDurationTask: Task<Void, Never>?
    private var announcementHandler: ((String) -> Void)?
    private var completionHandler: ((SpeechInputCompletion) -> Void)?
    private var didInstallTap = false
    private var recognitionStartedAt: Date?
    private var lastSoundAt: Date?
    private var hasDetectedSound = false
    private var currentRecognizedText = ""

    static let initialSilenceTimeout: TimeInterval = 8
    static let trailingSilenceTimeout: TimeInterval = 3
    nonisolated static let maximumRecognitionDuration: TimeInterval = 60
    static let speechPowerThreshold: Float = 0.012
    /// 开麦后忽略音量检测的一小段。挡的是自己放出来的起音提示，见 `markSoundDetectedFromInputLevel()`。
    /// 系统音 1113 约 0.2~0.3 秒，取 0.4 秒留一点余量；这段时间里用户真开口了也不会漏 ——
    /// 首次静音上限是 8 秒，识别结果那一路照常生效。
    static let inputWarmUpWindow: TimeInterval = 0.4
    static let keyboardFallbackErrorMessage = "语音识别失败，请使用键盘输入。"
    /// 见 `startRecordingWhenApplicationIsActive`（`SpeechInputService+Authorization.swift`）。
    let isApplicationActive: @MainActor () -> Bool
    /// 录音期间要闭嘴的播报服务（#571），见 `SpeechInputService+PlaybackGate.swift`。
    weak var playbackGate: VoiceService?

    init(audioSession: (any SpeechAudioSessionManaging)? = nil, isApplicationActive: (@MainActor () -> Bool)? = nil) {
        self.audioSession = audioSession ?? SystemSpeechAudioSession()
        self.isApplicationActive = isApplicationActive ?? { UIApplication.shared.applicationState == .active }
    }

    /// 启动时就把音频分类定下来。**由 `blindRunApp` 在启动阶段调一次。**
    ///
    /// 在此之前，整个 App **从来没有人配过音频会话** —— `setCategory` 只出现在本类里，
    /// 而它只在第一次开麦时才跑。也就是说冷启动到第一次录音之间，会话一直是系统默认的
    /// `.soloAmbient`，合成器要自己去协商一个会话，第一句话因此有一段可感知的延迟
    /// （2026-08-06 真机报的「点开始约跑之后要等一下才开始读」）。
    ///
    /// **只配分类，不激活**：激活会立刻打断用户正在听的音乐，而这时候我们还没有任何话要说。
    /// 分类本身不打断，只是让随后合成器的隐式激活落在 `.playback` 上，而不是随机的默认值。
    /// 取的值与 `restorePlaybackAudioSession()` 完全一致 —— 冷启动状态和录音结束后的状态
    /// 从此是同一个，少一种需要单独推理的情形。
    ///
    /// 刻意**不放进 `init`**：那会让每一个构造出替身的用例都先记一次会话操作，
    /// 而它们断言的是「录音停下来时依次做了什么」，多一条开头就全错。构造函数做音频 I/O
    /// 本身也是意外行为 —— 启动该做的事就写在启动那一段里。
    func prepareForPlaybackAtLaunch(playbackGate: VoiceService? = nil) {
        self.playbackGate = playbackGate
        do {
            try audioSession.configurePlaybackCategory()
        } catch {
            // 配不上不该挡住 App 起来：合成器仍会自己协商一个会话，只是回到从前那样有延迟。
            logger.error("启动时配置播放音频分类失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    var activeFieldId: String? {
        activeField?.rawValue
    }

    /// Returns whether the given field is currently being listened to.
    func isListening(for field: SpeechInputField) -> Bool {
        isListening && activeField == field
    }

    /// Returns whether the given field owns the current recognition session,
    /// including the pending authorization window before recording starts.
    func hasRecognitionSession(for field: SpeechInputField) -> Bool {
        activeField == field
    }

    func startRecognition(
        field: SpeechInputField,
        onTextChanged: @escaping (String) -> Void,
        onAnnouncement: ((String) -> Void)? = nil,
        onCompletion: ((SpeechInputCompletion) -> Void)? = nil
    ) {
        if stopActiveRecognitionIfNeeded(beforeStarting: field) {
            return
        }

        announcementHandler = onAnnouncement
        completionHandler = onCompletion

        recognitionStartTask?.cancel()
        let sessionID = UUID()
        recognitionSessionID = sessionID
        activeField = field
        errorMessage = nil
        lastStopReason = nil
        currentRecognizedText = ""
        recognitionStartTask = Task { [weak self] in
            guard let self else { return }
            let speechAuthorized = await requestSpeechAuthorization()
            guard isCurrentRecognitionSession(sessionID, field: field) else { return }
            guard speechAuthorized else {
                errorMessage = "语音识别不可用，请使用键盘输入。"
                announce(errorMessage)
                clearRecognitionStartState(marking: .error)
                lastStopReason = .error
                return
            }

            let microphoneAuthorized = await requestMicrophoneAuthorization()
            guard isCurrentRecognitionSession(sessionID, field: field) else { return }
            guard microphoneAuthorized else {
                errorMessage = "麦克风不可用，请使用键盘输入。"
                announce(errorMessage)
                clearRecognitionStartState(marking: .error)
                lastStopReason = .error
                return
            }

            await startRecordingWhenApplicationIsActive(sessionID: sessionID, field: field) { self.beginRecognition(onTextChanged: onTextChanged) }
            if recognitionStartTask != nil, recognitionSessionID == sessionID {
                recognitionStartTask = nil
            }
        }
    }

    func stopRecognition() {
        stopAudioRecognition(reason: .manual, clearActiveField: true, announce: true, notifyCompletion: true, clearHandlers: true, invalidateSession: true)
    }

    func cancelRecognitionForLifecycle() {
        stopAudioRecognition(reason: .manual, clearActiveField: true, announce: false, notifyCompletion: false, clearHandlers: true, invalidateSession: true)
    }

    @discardableResult
    private func stopActiveRecognitionIfNeeded(beforeStarting field: SpeechInputField) -> Bool {
        if isListening && activeField == field {
            stopAudioRecognition(reason: .manual, clearActiveField: true, announce: true, notifyCompletion: true, clearHandlers: true)
            return true
        }

        if isListening {
            stopAudioRecognition(reason: .manual, clearActiveField: true, announce: true, notifyCompletion: true, clearHandlers: true)
        }

        return false
    }

    private func stopAudioRecognition(
        reason: SpeechInputStopReason,
        clearActiveField: Bool,
        announce: Bool,
        notifyCompletion: Bool,
        clearHandlers: Bool,
        invalidateSession: Bool = true,
        announcementAfterRestoration: String? = nil
    ) {
        let wasListening = isListening
        let isAudioEngineRunning = isAudioEngineCreated && audioEngine.isRunning
        let hadAudioRecognitionSession = wasListening
            || isAudioEngineRunning
            || didInstallTap
            || recognitionRequest != nil
            || recognitionTask != nil
        let completedField = activeField
        let completedText = currentRecognizedText
        let completedHandler = completionHandler
        cancelStopTimers()
        if invalidateSession {
            recognitionSessionID = UUID()
            recognitionStartTask?.cancel()
            recognitionStartTask = nil
        }

        if isAudioEngineRunning {
            audioEngine.stop()
        }
        if didInstallTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            didInstallTap = false
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isListening = false
        if wasListening || reason == .error || (invalidateSession && completedField != nil) {
            lastStopReason = reason
        }
        recognitionStartedAt = nil
        lastSoundAt = nil
        hasDetectedSound = false
        currentRecognizedText = ""
        if clearActiveField {
            activeField = nil
        }

        if hadAudioRecognitionSession {
            restorePlaybackAudioSession()
        }

        // 结束提示放在音频会话切回播放之后：录音会话下放系统音会被路由到录音链路，用户可能根本听不见。
        if wasListening {
            RecordingCue.end()
        }

        self.announce(announcementAfterRestoration)

        if announce && wasListening {
            self.announce(reason.announcement)
        }

        if notifyCompletion, (wasListening || reason == .error), let completedField {
            completedHandler?(SpeechInputCompletion(
                field: completedField,
                recognizedText: completedText,
                reason: reason
            ))
        }

        finishStopping(clearingHandlers: clearHandlers)
    }

    /// 停录的最后一步：清回调，再放开播报（#571）。放在最后，停录提示和完成回调里同步发出的话就都已排进闸里。
    private func finishStopping(clearingHandlers: Bool) {
        if clearingHandlers {
            announcementHandler = nil
            completionHandler = nil
        }
        releasePlaybackHold()
    }

    /// 「起听成功」的状态转换 —— 生产路径与测试替身共用的唯一出口。
    ///
    /// 抽出来是因为替身此前**少做了四件事**（`isSpeechPathUnavailable` 复位、两个静音检测游标、
    /// 以及起音提示 `RecordingCue.begin()`），于是「起音提示丢了」这类缺陷在测试里根本看不见。
    /// 与 `clearRecognitionStartState` 是同一个理由：成功与失败各有一个共同出口，
    /// 下一条新增的路径自动受益，而不是每个调用点各补一遍、各漏一遍。
    ///
    /// 计时器**刻意不在其中**：它依赖真实音频轮询，替身起了会在 8 秒后把自己停掉。
    func markRecognitionStarted() {
        isListening = true
        lastStopReason = nil
        // 真的起听成功了，之前那次「语音链路不可用」的判断作废（授权可能刚被补授、recognizer 可能刚恢复）。
        isSpeechPathUnavailable = false
        recognitionStartedAt = Date()
        lastSoundAt = nil
        hasDetectedSound = false
        currentRecognizedText = ""
        RecordingCue.begin()
        holdPlaybackWhileRecording()
    }

    func isCurrentRecognitionSession(_ sessionID: UUID, field: SpeechInputField) -> Bool {
        recognitionSessionID == sessionID && activeField == field && !Task.isCancelled
    }

    /// 启动阶段失败的共同出口：授权被拒（语音 / 麦克风）、recognizer 不可用都经由这里。
    ///
    /// **必须在清空 handler 之前送出一次终局完成。** 这条路径不经过 `stopAudioRecognition`，
    /// 而调用方只能靠完成回调发现语音这条路断了 —— `VoiceOrderWizard` 漏掉它就会停在
    /// `isRunning = true` 上无限静默等待，而看不见屏幕的人没有任何别的方式察觉。
    /// 修在这个共同出口而不是三个调用点：下一条新增的启动失败路径会自动受益。
    ///
    /// 幂等由「先取引用再置 nil」保证：第二次调用时 `activeField` 与 `completionHandler` 均已为空。
    private func clearRecognitionStartState(marking reason: SpeechInputStopReason) {
        let completedField = activeField
        let completedHandler = completionHandler

        recognitionSessionID = UUID()
        recognitionStartTask = nil
        activeField = nil
        lastStopReason = reason
        isSpeechPathUnavailable = true
        announcementHandler = nil
        completionHandler = nil

        if let completedField {
            completedHandler?(SpeechInputCompletion(
                field: completedField,
                recognizedText: "",
                reason: reason
            ))
        }
    }

    private func beginRecognition(onTextChanged: @escaping (String) -> Void) {
        guard recognizer?.isAvailable == true else {
            errorMessage = "语音识别暂不可用，请使用键盘输入。"
            announce(errorMessage)
            clearRecognitionStartState(marking: .error)
            return
        }

        stopAudioRecognition(reason: .manual, clearActiveField: false, announce: false, notifyCompletion: false, clearHandlers: false, invalidateSession: false)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request

        do {
            audioSessionDiagnosticMessage = nil
            try audioSession.configureRecordingCategory()
            try audioSession.activateRecording()
        } catch {
            handleRecognitionStartupFailure("语音输入启动失败，请使用键盘输入。")
            return
        }

        guard audioSession.isInputAvailable,
              audioSession.inputNumberOfChannels > 0,
              audioSession.sampleRate > 0 else {
            handleRecognitionStartupFailure("麦克风不可用，请使用键盘输入。")
            return
        }

        let inputNode = audioEngine.inputNode
        guard let recordingFormat = validRecordingFormat(from: inputNode) else {
            handleRecognitionStartupFailure("麦克风不可用，请使用键盘输入。")
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self, weak request] buffer, _ in
            if SpeechInputService.containsAudibleSpeech(in: buffer) {
                Task { @MainActor in
                    self?.markSoundDetectedFromInputLevel()
                }
            }
            request?.append(buffer)
        }
        didInstallTap = true

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            handleRecognitionStartupFailure("语音输入启动失败，请使用键盘输入。")
            return
        }

        markRecognitionStarted()
        startStopTimers()
        // 开麦后不发通告：朗读会被录进转写（#558），开麦信号只靠 `RecordingCue.begin()` 的提示音与震动。
        recognitionTask = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    let recognizedText = result.bestTranscription.formattedString
                    self.currentRecognizedText = recognizedText
                    onTextChanged(recognizedText)
                    if !recognizedText.trimmed.isEmpty {
                        self.markSoundDetected()
                    }
                    if result.isFinal {
                        self.stopAudioRecognition(reason: .finalResult, clearActiveField: true, announce: true, notifyCompletion: true, clearHandlers: true)
                    }
                }
                if error != nil, self.isListening {
                    self.errorMessage = SpeechInputStopReason.error.announcement
                    self.stopAudioRecognition(reason: .error, clearActiveField: true, announce: true, notifyCompletion: true, clearHandlers: true)
                }
            }
        }
    }

    private func handleRecognitionStartupFailure(_ message: String) {
        errorMessage = message
        stopAudioRecognition(
            reason: .error,
            clearActiveField: true,
            announce: false,
            notifyCompletion: true,
            clearHandlers: true,
            announcementAfterRestoration: message
        )
    }

    private func validRecordingFormat(from inputNode: AVAudioInputNode) -> AVAudioFormat? {
        let outputFormat = inputNode.outputFormat(forBus: 0)
        if outputFormat.hasValidSampleRateAndChannels {
            return outputFormat
        }

        let inputFormat = inputNode.inputFormat(forBus: 0)
        if inputFormat.hasValidSampleRateAndChannels {
            return inputFormat
        }

        return nil
    }

    private func startStopTimers() {
        cancelStopTimers()

        silenceMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                await MainActor.run {
                    self?.stopIfSilent()
                }
            }
        }

        maxDurationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.maximumRecognitionDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isListening else { return }
                self.stopAudioRecognition(reason: .maxDuration, clearActiveField: true, announce: true, notifyCompletion: true, clearHandlers: true)
            }
        }
    }

    private func cancelStopTimers() {
        silenceMonitorTask?.cancel()
        silenceMonitorTask = nil
        maxDurationTask?.cancel()
        maxDurationTask = nil
    }

    /// 整句下单那一轮的静音阈值。
    ///
    /// 起点是「字段听写的 3 秒是给『说一个地名』定的，组织一整句会中途停顿」，这个判断没错，
    /// 错的是往上调过了头 —— 曾经取 12 秒。
    ///
    /// **12 秒站不住的三个理由**：自发语音的停顿时长呈对数正态，三个峰在 150ms / 500ms / 1500ms，
    /// 第三个峰就是句内最长的那类停顿；Dialogflow 的 no-speech 默认值是 5 秒，12 是它的 2.4 倍；
    /// 而 Nielsen 的 10 秒是「注意力还留在当前操作上」的上限，超过就得给进度反馈。
    /// 看不见屏幕的人对着一个没有任何反应的麦克风等 12 秒，判定不是「系统在等我」而是「死机了」。
    ///
    /// 取 **2 秒**：盖住 1500ms 那个峰再留 500ms 余量，同时远在「以为死机」区之外。
    /// 首次静音（压根没人说话）从 15 秒降到 8 秒，同理。
    ///
    /// 纯静音兜底在任何取值下都会牺牲一部分人，所以显式结束通道必须一直在：
    /// 整块内容区可点（原语音预约页的 `blindBookingFinishSpeakingSurface`，界面 #810 已删）和 Magic Tap 都直接收音。
    private var activeInitialSilenceTimeout: TimeInterval {
        activeField == .voiceOrderFreeform ? 8 : Self.initialSilenceTimeout
    }

    private var activeTrailingSilenceTimeout: TimeInterval {
        activeField == .voiceOrderFreeform ? 2 : Self.trailingSilenceTimeout
    }

    private func stopIfSilent() {
        guard isListening, let recognitionStartedAt else { return }
        let now = Date()
        if !hasDetectedSound, now.timeIntervalSince(recognitionStartedAt) >= activeInitialSilenceTimeout {
            stopAudioRecognition(
                reason: .silenceTimeout(hadDetectedSound: false),
                clearActiveField: true,
                announce: true,
                notifyCompletion: true,
                clearHandlers: true
            )
            return
        }
        if hasDetectedSound,
           let lastSoundAt,
           now.timeIntervalSince(lastSoundAt) >= activeTrailingSilenceTimeout {
            stopAudioRecognition(
                reason: .silenceTimeout(hadDetectedSound: true),
                clearActiveField: true,
                announce: true,
                notifyCompletion: true,
                clearHandlers: true
            )
        }
    }

    private func markSoundDetected() {
        hasDetectedSound = true
        lastSoundAt = Date()
    }

    /// 音量那一路的入口。**开头一小段要丢掉。**
    ///
    /// 录音分类改成 `.playAndRecord` 之后，起音提示是真的从扬声器放出来的，而 `.measurement` 模式
    /// 没有回声消除 —— 那一声会被自己的麦克风录进来。若把它当成「用户开口了」，静音判定会立刻从
    /// 首次静音（8 秒）切到尾静音（整句轮 2 秒）：一个刚听到提示、正在组织句子的人，会在还没开口时
    /// 就被掐掉一轮，然后听到一整单默认值的读回。**那比原来的缺陷更糟。**
    ///
    /// 只挡音量这一路。识别结果那一路（`!recognizedText.trimmed.isEmpty`）不受影响 ——
    /// 那是真的转出了字，提示音转不出字。
    private func markSoundDetectedFromInputLevel() {
        guard Self.acceptsInputLevelSound(startedAt: recognitionStartedAt, now: Date()) else { return }
        markSoundDetected()
    }

    private func announce(_ message: String?) {
        guard let message, !message.isEmpty else { return }
        announcementHandler?(message)
    }

    private func requestMicrophoneAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            audioSession.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func restorePlaybackAudioSession() {
        var recoveryFailures: [String] = []

        do {
            try audioSession.deactivateRecording()
        } catch {
            recoveryFailures.append("deactivate: \(error.localizedDescription)")
        }

        do {
            try audioSession.configurePlaybackCategory()
        } catch {
            recoveryFailures.append("category: \(error.localizedDescription)")
        }

        do {
            try audioSession.activatePlayback()
        } catch {
            recoveryFailures.append("activate: \(error.localizedDescription)")
        }

        guard !recoveryFailures.isEmpty else {
            audioSessionDiagnosticMessage = nil
            return
        }

        let message = "语音输入结束后恢复播放音频会话失败：\(recoveryFailures.joined(separator: "; "))"
        audioSessionDiagnosticMessage = message
        logger.error("\(message, privacy: .public)")
    }

    #if DEBUG
    func startRecognitionForTesting(fieldId: String) {
        guard let field = SpeechInputField(rawValue: fieldId) else {
            errorMessage = Self.keyboardFallbackErrorMessage
            activeField = nil
            isListening = false
            lastStopReason = .error
            return
        }
        startRecognitionForTesting(field: field)
    }

    func startRecognitionForTesting(
        field: SpeechInputField,
        onAnnouncement: ((String) -> Void)? = nil,
        onCompletion: ((SpeechInputCompletion) -> Void)? = nil
    ) {
        if stopActiveRecognitionIfNeeded(beforeStarting: field) {
            return
        }

        recognitionSessionID = UUID()
        activeField = field
        announcementHandler = onAnnouncement
        completionHandler = onCompletion
        markRecognitionStarted()
    }

    func failRecognitionStartupForTesting(_ message: String) {
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        handleRecognitionStartupFailure(message)
    }

    /// 模拟语音 / 麦克风授权被拒，或 recognizer 不可用 —— 三者共用 `clearRecognitionStartState`。
    /// 真实路径依赖系统授权弹窗，单测环境拿不到，所以在这一层开测试接缝。
    func denyAuthorizationForTesting() {
        clearRecognitionStartState(marking: .error)
    }

    @discardableResult
    func startPendingAuthorizationForTesting(
        field: SpeechInputField,
        onCompletion: ((SpeechInputCompletion) -> Void)? = nil
    ) -> UUID {
        if stopActiveRecognitionIfNeeded(beforeStarting: field) {
            recognitionSessionID = UUID()
        }
        let sessionID = UUID()
        recognitionSessionID = sessionID
        activeField = field
        isListening = false
        recognitionStartedAt = nil
        lastStopReason = nil
        currentRecognizedText = ""
        completionHandler = onCompletion
        return sessionID
    }

    func simulateAuthorizationCompletionForTesting(
        sessionID: UUID,
        field: SpeechInputField
    ) {
        guard isCurrentRecognitionSession(sessionID, field: field) else { return }
        markRecognitionStarted()
    }

    func finishRecognitionForTesting(
        text: String,
        reason: SpeechInputStopReason = .finalResult
    ) {
        currentRecognizedText = text
        stopAudioRecognition(reason: reason, clearActiveField: true, announce: false, notifyCompletion: true, clearHandlers: true)
    }

    func simulateRecognitionFailureForTesting(field: SpeechInputField) {
        activeField = field
        isListening = true
        errorMessage = Self.keyboardFallbackErrorMessage
        stopAudioRecognition(reason: .error, clearActiveField: true, announce: false, notifyCompletion: true, clearHandlers: true)
    }

    func triggerSilenceTimeoutForTesting(hadDetectedSound: Bool) {
        hasDetectedSound = hadDetectedSound
        stopAudioRecognition(
            reason: .silenceTimeout(hadDetectedSound: hadDetectedSound),
            clearActiveField: true,
            announce: false,
            notifyCompletion: true,
            clearHandlers: true
        )
    }
    #endif
}

private extension AVAudioFormat {
    var hasValidSampleRateAndChannels: Bool {
        sampleRate > 0 && channelCount > 0
    }
}
