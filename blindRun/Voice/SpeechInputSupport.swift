import AudioToolbox
import AVFoundation
import Combine
import Foundation
import OSLog
import Speech
import UIKit

// MARK: - Speech Audio Session

@MainActor
protocol SpeechAudioSessionManaging: AnyObject {
    var isInputAvailable: Bool { get }
    var inputNumberOfChannels: Int { get }
    var sampleRate: Double { get }

    func requestRecordPermission(_ response: @escaping (Bool) -> Void)
    func configureRecordingCategory() throws
    func activateRecording() throws
    func deactivateRecording() throws
    func configurePlaybackCategory() throws
    func activatePlayback() throws
}

@MainActor
final class SystemSpeechAudioSession: SpeechAudioSessionManaging {
    private let session: AVAudioSession

    init(session: AVAudioSession = .sharedInstance()) {
        self.session = session
    }

    var isInputAvailable: Bool { session.isInputAvailable }
    var inputNumberOfChannels: Int { session.inputNumberOfChannels }
    var sampleRate: Double { session.sampleRate }

    func requestRecordPermission(_ response: @escaping (Bool) -> Void) {
        session.requestRecordPermission(response)
    }

    /// 录音期间的音频分类。**必须是允许播放的那一种。**
    ///
    /// 曾经是 `.record`。那个分类根本不开输出通道，于是 `RecordingCue.begin()`
    /// （在 `markRecognitionStarted()` 里，跑在 `activateRecording()` 之后）放出去的起音提示
    /// 用户一声都听不见 —— 而对全盲用户，那一声是判断「麦克风开没开」的唯一非视觉信号。
    /// 2026-08-06 真机手测报的「没有任何弹出语音的声音提示」就是这条。
    ///
    /// 收音那一端 2026-08-06 已经因为同一个原因修过（`stopAudioRecognition` 把 `RecordingCue.end()`
    /// 推到会话切回播放之后，并留了断言）。起音这一端当时漏了：它不能靠「推到之后」解决 ——
    /// 录音正要开始，没有「之后」可推。所以改的是分类本身。
    ///
    /// `.defaultToSpeaker` 不能省：`.playAndRecord` 默认把输出路由到听筒，
    /// 提示音会小到等于没有。
    static let recordingCategory: AVAudioSession.Category = .playAndRecord
    static let recordingCategoryOptions: AVAudioSession.CategoryOptions = [.duckOthers, .defaultToSpeaker]

    /// 录音期间的 mode。**2026-08-06 由 `.measurement` 改为 `.default`。**
    ///
    /// `.measurement` 是给测量类 App 用的：它把系统的信号处理降到最低，对**只录不放**的
    /// 识别场景确实更准（Apple 的语音识别示例配的就是 `.record` + `.measurement`）。
    /// 但我们已经不是「只录不放」了 —— 起音提示要在录音会话下放出来。`.measurement` 下
    /// 输出增益被压得很低，真机连续两轮都反馈「声音不够响」。
    ///
    /// 取 `.default`：`.playAndRecord` + `.defaultToSpeaker` + `.default` 是同时收放的常规组合。
    /// 代价是输入侧多了一层系统处理，理论上对识别有影响 —— 但**提示音听不见是确定的可用性
    /// 损失，识别精度的变化是推测的**，先保住前者。若真机发现识别变差，再回头考虑
    /// 「提示音改在切录音会话之前放」这条更绕的路。
    static let recordingMode: AVAudioSession.Mode = .default

    func configureRecordingCategory() throws {
        try session.setCategory(
            Self.recordingCategory,
            mode: Self.recordingMode,
            options: Self.recordingCategoryOptions
        )
    }

    func activateRecording() throws {
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    func deactivateRecording() throws {
        try session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// 播报期间的音频分类。**`.duckOthers` 不能省。**
    ///
    /// `状态清单.md` §全局规则逐字：「音乐只压低不暂停」。此前是 `options: []` ——
    /// `.playback` 不带混音选项会**打断**其它音频，表现是每念一句话就把用户的音乐掐停一次，
    /// 而跑步的人几乎都在放东西听。`.duckOthers` 会隐式带上 `mixWithOthers`
    /// （Apple 文档原话），于是变成压低音量、播完自动恢复。
    ///
    /// 仍然是 `.playback` 而不是 `.ambient`：`.playback` **静音档照常出声**，
    /// 而侧面静音拨杆是个盲人看不见、也想不到要去检查的物理开关
    /// （`RecordingCue` / `EmergencyAlarm` 都记着这条）。
    ///
    /// 与录音分类的 `.duckOthers` 是同一个选项，两边口径从此一致。
    static let playbackCategoryOptions: AVAudioSession.CategoryOptions = [.duckOthers]

    func configurePlaybackCategory() throws {
        try session.setCategory(.playback, mode: .spokenAudio, options: Self.playbackCategoryOptions)
    }

    func activatePlayback() throws {
        try session.setActive(true)
    }
}

// MARK: - Recording Cue

/// 录音起止的**非视觉**提示。
///
/// 这是全盲用户可用性的底线，不是装饰：AppleVis 上对语音类 App「按下之后全程没有任何反馈」
/// 的评测原话是「感觉从没找真实盲人测试过」；另一条对 iMessage 语音消息的抱怨是「打开就开始录，
/// 很难干净地停下来，唯一的反馈是结束时的一声」。屏幕上的波形动画对全盲用户是零价值。
///
/// ~~声音走系统自带的 `begin_record` / `end_record`（1113 / 1114）~~ —— **2026-08-06 真机推翻。**
///
/// `AudioServicesPlaySystemSound` 走的是**响铃 / 系统提示音通道**，受侧面静音拨杆和响铃音量控制；
/// 而 TTS 走**媒体通道**，是另一套独立音量。于是出现了真机上那个现象：合成器念得清清楚楚，
/// 起止提示一声都没有 —— 用户的响铃是静音的，而他没有任何理由知道这件事。
///
/// **对全盲用户，这条提示不是通知，是他判断「麦克风开没开」的唯一非视觉信号，
/// 不能挂在一个他看不见、也想不到要去检查的物理开关上。** 所以改成自己合成一小段纯音、
/// 用 `AVAudioPlayer` 走 App 自己的音频会话播 —— 和 TTS 同一条通道，TTS 听得见它就听得见。
///
/// 两个音高可区分（Alexa 的 attention system 要求起止两个 earcon 音色不同）：起音 880 Hz、
/// 收音 587 Hz，各 120 ms，首尾 8 ms 淡入淡出防爆音。
///
/// 震动是为了戴耳机或环境嘈杂时仍然可感知 —— 两条通道互为备份，不是重复。
/// 触觉的语义按 Apple 文档分工：开始是「此刻发生了一件事」用 impact，结束是「一段过程完成了」
/// 用 notification。
@MainActor
enum RecordingCue {
    enum Kind: Equatable, Hashable { case begin, end }

    /// 播放器必须被持有，否则出了作用域就停 —— 提示音只有 120 ms，丢掉等于没响。
    ///
    /// **而且要按种类各持有一个、创建后永不释放。** 2026-08-16 之前这里是「每次发声 new 一个
    /// `AVAudioPlayer`、覆盖同一个静态槽」：一次提示 0.22 秒，而起听→停听在测试里只隔几微秒，
    /// 于是起音那个播放器在**还在播**的时候就被覆盖释放。音频队列随后把它自己的完成回调
    /// `-[AVAudioPlayer finishedPlaying:]` 派回主线程，打在那块已被复用的内存上 ——
    /// 真机表现是 `-[__NSDictionaryM finishedPlaying:] unrecognized selector` 或 signal segv，
    /// **崩在任意一条与音频无关的用例上**（同命令连跑两次：288 passed / 3 failed，随后 291 passed / 0 failed）。
    /// 生产里就是 App 当场挂掉，而看不见屏幕的用户只会觉得「点了没反应」。
    ///
    /// 常驻两个播放器就没有「播放中被释放」这个状态可言，顺带省掉每次发声的重复解码。
    /// 不变式由 `testRecordingCueReusesOnePlayerPerKind` 钉住。
    private static var players: [Kind: AVAudioPlayer] = [:]

    /// **双音提示，不是单音。** 起音上行（低→高）＝「开始了」，收音下行（高→低）＝「结束了」。
    ///
    /// 这是语音助手普遍的做法，也是调研 §6.1 引 Alexa attention system 的要求：起止两个 earcon
    /// 必须音色可区分。上行/下行比「两个不同音高的单音」好认得多 —— 人对音高**方向**的敏感度
    /// 远高于对绝对音高的记忆，不需要记住「880 是开始、587 是结束」。
    ///
    /// 2026-08-06 第三、四轮真机都反馈「声音不够响，可能会被盲人忽略」。单音正弦在感知响度上
    /// 天生吃亏：能量集中在一个频点，而人耳的响度感知是跨频带累加的。改双音之后每段更短
    /// （各 110 ms）但总时长相当，频谱铺开，同样峰值电平下明显更容易被注意到。
    static let beginToneFrequencies: [Double] = [660, 990]
    static let endToneFrequencies: [Double] = [880, 587]
    /// 单段时长；一次提示是两段，总长约 0.22 秒。
    static let toneSegmentDuration: TimeInterval = 0.11
    static var toneDuration: TimeInterval { toneSegmentDuration * 2 }

    static let beginToneData = ToneSynthesizer.wav(
        frequencies: beginToneFrequencies, segmentDuration: toneSegmentDuration
    )
    static let endToneData = ToneSynthesizer.wav(
        frequencies: endToneFrequencies, segmentDuration: toneSegmentDuration
    )

    #if DEBUG
    /// 测试替身。设了就**接管**发声与震动（跑测时不该真的响、真的震），并记下发生了哪一次。
    ///
    /// 这条接缝存在的理由不是「方便测试」，而是这段代码曾经因为**没有任何断言**被三份文档
    /// 集体误判成「尚未实现」（2026-08-06 订正）。没有守卫的实现，和不存在的实现在下一个人
    /// 眼里是一样的 —— 而对全盲用户，这是判断「麦克风开没开」的唯一非视觉信号。
    static var observerForTesting: ((Kind) -> Void)?
    #endif

    static func begin() { emit(.begin) }

    static func end() { emit(.end) }

    private static func emit(_ kind: Kind) {
        #if DEBUG
        if let observerForTesting {
            observerForTesting(kind)
            return
        }
        #endif
        playTone(kind)
        switch kind {
        case .begin:
            // 不 `prepare()` 的话首次触发常被系统丢掉 —— 而首次正是最要紧的那次：
            // 用户刚进语音下单，还不知道麦克风开没开。
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.prepare()
            generator.impactOccurred()
        case .end:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    /// 提示音放不出来**不该影响录音本身** —— 少一声提示是可用性损失，抛出去会把整条语音路径带崩。
    private static func playTone(_ kind: Kind) {
        do {
            let tonePlayer = try players[kind] ?? makePlayer(kind)
            // 复用同一个播放器，所以要自己回到开头；上一声还没播完时这就是重新触发。
            tonePlayer.currentTime = 0
            tonePlayer.play()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "AidRun", category: "SpeechInput")
                .error("录音提示音播放失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    private static func makePlayer(_ kind: Kind) throws -> AVAudioPlayer {
        let created = try AVAudioPlayer(data: kind == .begin ? beginToneData : endToneData)
        created.volume = 1
        created.prepareToPlay()
        players[kind] = created
        return created
    }

    #if DEBUG
    /// 让测试能对播放器**对身份**——「同一种提示音始终是同一个对象」正是防 use-after-free 的不变式。
    static func playerForTesting(_ kind: Kind) -> AVAudioPlayer? { players[kind] }
    #endif
}

// MARK: - Tone Synthesizer

/// 就地合成一小段 16-bit 单声道 PCM 纯音，包成 WAV 交给 `AVAudioPlayer`。
///
/// 为什么不打包音频资源：起止两声各 120 ms 的正弦波，合成比维护两个二进制资源更简单，
/// 也不用动 `project.pbxproj`。为什么不用 `AudioServicesPlaySystemSound`：见 `RecordingCue` 的说明，
/// 那条走响铃通道，会被静音拨杆关掉。
enum ToneSynthesizer {
    static let sampleRate = 44_100

    /// 首尾各 8 ms 淡入淡出。直接切方波边缘会有「咔」的爆音，对贴着耳朵听的用户尤其难受。
    static let fadeSeconds = 0.008

    /// 基频 + 一个八度泛音。纯正弦在感知响度上偏「闷」，加谐波能在同样峰值电平下明显更容易被注意到
    /// —— 2026-08-06 真机反馈「声音不大，可能会被盲人忽略」，这是三处调整之一。
    static let overtoneRatio = 0.35

    /// 把若干段等长纯音（各自带八度泛音）首尾相接成一条 WAV。
    /// 两段就是一个上行或下行的「叮咚」，方向本身携带语义。
    static func wav(
        frequencies: [Double],
        segmentDuration: TimeInterval,
        amplitude: Double = 0.95
    ) -> Data {
        var pcm = Data()
        for frequency in frequencies {
            pcm.append(segment(frequency: frequency, duration: segmentDuration, amplitude: amplitude))
        }
        return container(pcm: pcm)
    }

    private static func segment(frequency: Double, duration: TimeInterval, amplitude: Double) -> Data {
        let frameCount = Int(Double(sampleRate) * duration)
        var pcm = Data(capacity: frameCount * 2)
        // 基频与八度加在一起会超过 1，先归一化再乘振幅，否则削顶会变成刺耳的失真。
        let normalizer = 1 + overtoneRatio
        for frame in 0..<frameCount {
            let time = Double(frame) / Double(sampleRate)
            // 每段自己淡入淡出：段与段之间不做淡化的话，频率突变处会有一声「咔」。
            let envelope = max(0, min(min(time, duration - time) / fadeSeconds, 1))
            let fundamental = sin(2 * .pi * frequency * time)
            let overtone = sin(2 * .pi * frequency * 2 * time) * overtoneRatio
            let value = (fundamental + overtone) / normalizer * envelope * amplitude
            var sample = Int16(max(-1, min(1, value)) * Double(Int16.max))
            withUnsafeBytes(of: &sample) { pcm.append(contentsOf: $0) }
        }
        return pcm
    }

    /// 声音路线（`RunRouteSonification`）也用它包双声道 PCM，所以不是 private。
    /// `nonisolated`：声音路线在后台任务里合成。
    nonisolated static func container(pcm: Data, channels: Int = 1, bitsPerSample: Int = 16, sampleRate: Int = 44_100) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(channels))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * channels * bitsPerSample / 8))
        append(UInt16(channels * bitsPerSample / 8))
        append(UInt16(bitsPerSample))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(pcm.count))
        data.append(pcm)
        return data
    }
}

// MARK: - Speech Input Field

enum SpeechInputField: String, CaseIterable, Identifiable {
    case startPlaceSearch
    case startLocationDescription
    case destinationRoute
    case remark
    case ratingFeedback
    case volunteerServiceSummary
    // #795：订单页以外的三个自由文字框（`VoiceDictationButton`）。
    case runnerMessage
    case userReportDetail
    case supportTicketContent, profileSupplement // profileSupplement：#812 资料核对清单两张卡共用的「补充说明」
    case profileNickname // #796：改昵称页。整框替换（`VoiceTextField`），不接在旧昵称后面
    // 语音下单向导的槽位。与上面的字段听写共用同一套授权/静音超时/最长时长，
    // 区别只在识别结果不回填输入框，而是交给后端解析端点。
    /// 整句下单：用户一次说完时间与时长（地点待后端支持整句抽取后并入，见 `VoiceOrderWizard`）。
    case voiceOrderFreeform
    /// 复述后的指令轮：「确认」或「改地点/改时间/改时长」。只做本地判定，不发任何请求。
    case voiceOrderConfirm
    case voiceOrderStartPlace
    case voiceOrderStartTime
    case voiceOrderDuration
    // 盲人端「问一句」查订单状态。与下单向导共用同一套授权 / 静音超时 / 最长时长，
    // 区别是识别结果完全在本地判（`VoiceStatusQuery`），不发任何请求。
    /// 问题那一轮：「志愿者还有多远」「几点开始」。
    case voiceStatusQuery
    /// 复述号码后的确认那一轮。只做本地判定，判据与下单确认同一张白名单。
    case voiceStatusConfirmCall

    var id: String { rawValue }

    static func isAllowlisted(_ fieldId: String) -> Bool {
        Self(rawValue: fieldId) != nil
    }
}

// MARK: - Speech Input Stop Reason

enum SpeechInputStopReason: Equatable {
    case manual
    case finalResult
    case silenceTimeout(hadDetectedSound: Bool)
    case maxDuration
    case error

    var announcement: String {
        switch self {
        case .manual:
            return "语音输入已关闭。"
        case .finalResult:
            return "语音输入已停止。"
        case .silenceTimeout(let hadDetectedSound):
            return hadDetectedSound ? "语音输入已停止。" : "未检测到声音，已停止语音输入。"
        case .maxDuration:
            return "语音输入已达到最长时间，已停止。"
        case .error:
            return "语音识别失败，请使用键盘输入。"
        }
    }

    var shouldTriggerSearchWithRecognizedText: Bool {
        switch self {
        case .manual, .finalResult, .silenceTimeout(hadDetectedSound: true), .maxDuration:
            return true
        case .silenceTimeout(hadDetectedSound: false), .error:
            return false
        }
    }
}

struct SpeechInputCompletion: Equatable {
    let field: SpeechInputField
    let recognizedText: String
    let reason: SpeechInputStopReason
}
