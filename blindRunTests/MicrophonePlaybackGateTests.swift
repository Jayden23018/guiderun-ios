import XCTest
@testable import blindRun

/// #571：录音期间 App 自己的播报先攒着，停麦后按先后念（`VoiceService` 的麦克风闸）。
///
/// 断言一律看 `spokenHistoryForTesting` 整个数组，不看 `lastSpokenText`：
/// 这里要抓的回归是「后到的同档句子切断先到的」，那种回归里最后一句往往是对的
/// （记忆 `later-speak-silently-cuts-the-earlier-one`）。
/// 合成器的 `didFinish` 在单测里不可控，接下一条用 `clearStaleUtteranceIfNeeded(now: .distantFuture)` 推进，
/// 与 `AnnouncementQueueTests` 同一做法。
@MainActor
final class MicrophonePlaybackGateTests: XCTestCase {

    private func makeRecordingPair() -> (VoiceService, SpeechInputService) {
        RecordingCue.observerForTesting = { _ in }
        AnnouncementCue.observerForTesting = { _ in }
        addTeardownBlock { @MainActor in
            RecordingCue.observerForTesting = nil
            AnnouncementCue.observerForTesting = nil
        }
        let voice = VoiceService()
        voice.isCallActive = { false }
        voice.resetSpokenHistoryForTesting()
        let input = SpeechInputService(audioSession: MockSpeechAudioSession())
        input.playbackGate = voice
        return (voice, input)
    }

    func testSpeechDuringRecordingWaitsUntilTheMicrophoneCloses() {
        let (voice, input) = makeRecordingPair()
        input.startRecognitionForTesting(field: .remark)

        voice.speak("陪跑员已出发，正在前往出发地点。")
        voice.announce("已复制邀请码")

        XCTAssertEqual(voice.spokenHistoryForTesting, [], "录音期间合成器不许出声，否则会被录进转写")
        XCTAssertNil(voice.lastVoiceOverAnnouncement, "读屏通告同样从扬声器出来，也要等")
        XCTAssertFalse(voice.isSpeaking)

        input.finishRecognitionForTesting(text: "带一瓶水")

        XCTAssertEqual(voice.spokenHistoryForTesting, ["陪跑员已出发，正在前往出发地点。"], "停麦后要把攒下的念出来")
        voice.stop()
    }

    func testHeldSpeechPlaysInOrderAfterTheMicrophoneClosesWithoutCuttingEachOther() {
        let (voice, input) = makeRecordingPair()
        input.startRecognitionForTesting(field: .remark)

        voice.speak("陪跑员已出发，正在前往出发地点。")
        voice.speak("陪跑员已到达出发地点。")
        voice.speak("陪跑员已出发，正在前往出发地点。")
        input.finishRecognitionForTesting(text: "带一瓶水")

        XCTAssertEqual(voice.spokenHistoryForTesting, ["陪跑员已出发，正在前往出发地点。"])

        // 补念期间新来一句同档的：排在后面，不许把正在补念的那句切断。
        voice.speak("已为你填入备注。")
        XCTAssertEqual(
            voice.spokenHistoryForTesting,
            ["陪跑员已出发，正在前往出发地点。"],
            "同档后到的切断正在补念的那句 —— 这次切断是闸自己造成的"
        )

        voice.clearStaleUtteranceIfNeeded(now: .distantFuture)
        voice.clearStaleUtteranceIfNeeded(now: .distantFuture)

        XCTAssertEqual(
            voice.spokenHistoryForTesting,
            ["陪跑员已出发，正在前往出发地点。", "陪跑员已到达出发地点。", "已为你填入备注。"],
            "按到达先后各念一次；逐字相同的第三句不再念"
        )
        voice.stop()
    }

    /// 录音和求助同时发生：先停麦，再念求助，调用方照常收到完成回调（否则语音向导会一直等下去）。
    func testEmergencySpeechStopsTheMicrophoneAndIsSpokenFirst() {
        let (voice, input) = makeRecordingPair()
        var completions: [SpeechInputCompletion] = []
        input.startRecognitionForTesting(field: .remark, onCompletion: { completions.append($0) })
        voice.speak("陪跑员已出发，正在前往出发地点。")

        voice.speak("求助已发出。", priority: .emergency)

        XCTAssertFalse(input.isListening, "求助不等用户说完：先停麦")
        XCTAssertEqual(completions.count, 1, "停麦必须送出完成回调")
        XCTAssertEqual(voice.spokenHistoryForTesting, ["求助已发出。"], "求助排在攒下的各句前面")

        voice.clearStaleUtteranceIfNeeded(now: .distantFuture)
        XCTAssertEqual(voice.spokenHistoryForTesting, ["求助已发出。", "陪跑员已出发，正在前往出发地点。"])
        voice.stop()
    }

    func testSpeechStillPlayingWhenTheMicrophoneOpensIsStoppedAndRepeatedAfterwards() {
        let (voice, input) = makeRecordingPair()
        voice.speak("陪跑员已到达出发地点。")
        XCTAssertTrue(voice.isSpeaking)

        input.startRecognitionForTesting(field: .remark)
        XCTAssertFalse(voice.isSpeaking, "开麦时还在念的那句要当场停下，否则会被录进去")

        input.finishRecognitionForTesting(text: "带一瓶水")
        XCTAssertEqual(
            voice.spokenHistoryForTesting,
            ["陪跑员已到达出发地点。", "陪跑员已到达出发地点。"],
            "被开麦打断的那句停麦后整句重念，不能只留半句"
        )
        voice.stop()
    }

    /// 走散 / 失联这类警示（AGENTS §6）与求助同样先停麦再念，排在已攒的普通句子前面。
    func testAlertDuringRecordingStopsTheMicrophoneAndIsSpokenBeforeOrdinarySpeech() {
        let (voice, input) = makeRecordingPair()
        var completions: [SpeechInputCompletion] = []
        input.startRecognitionForTesting(field: .remark, onCompletion: { completions.append($0) })
        voice.speak("陪跑员已出发，正在前往出发地点。")

        voice.speak("你们可能走散了，请停下等一等。", priority: .alert)

        XCTAssertFalse(input.isListening, "安全警示不等用户说完：先停麦")
        XCTAssertEqual(completions.count, 1, "停麦必须送出完成回调")
        XCTAssertEqual(voice.spokenHistoryForTesting, ["你们可能走散了，请停下等一等。"], "警示排在攒下的普通句子前面")

        voice.clearStaleUtteranceIfNeeded(now: .distantFuture)
        XCTAssertEqual(
            voice.spokenHistoryForTesting,
            ["你们可能走散了，请停下等一等。", "陪跑员已出发，正在前往出发地点。"]
        )
        voice.stop()
    }

    /// 停麦回调丢了、之后也再没有新播报：到 `microphoneHoldLimit` 闸自己打开，攒下的照念。
    func testHeldSpeechIsSpokenWhenTheHoldExpiresWithoutAStopCallback() {
        let voice = VoiceService()
        voice.isCallActive = { false }
        voice.resetSpokenHistoryForTesting()
        var scheduledDelay: TimeInterval?
        var fireExpiry: (@MainActor () -> Void)?
        voice.microphoneGate.scheduleExpiry = { delay, fire in
            scheduledDelay = delay
            fireExpiry = fire
            return Task {}
        }
        let recorder = NSObject()

        withExtendedLifetime(recorder) {
            voice.microphoneDidOpen(by: recorder, interrupt: {})
            voice.speak("陪跑员已出发，正在前往出发地点。")
            XCTAssertEqual(voice.spokenHistoryForTesting, [], "开着麦不出声")

            fireExpiry?()
        }

        XCTAssertEqual(scheduledDelay, VoiceService.microphoneHoldLimit)
        XCTAssertEqual(voice.spokenHistoryForTesting, ["陪跑员已出发，正在前往出发地点。"], "到点没停麦也要把攒下的念出来")
        voice.stop()
    }

    /// 正常停麦取消定时；上一次开麦的定时晚到，不许关掉这一次开着的麦。
    func testNormalStopCancelsTheExpiryAndALateExpiryDoesNotOpenTheNextHold() {
        let (voice, input) = makeRecordingPair()
        var scheduled: [(task: Task<Void, Never>, fire: @MainActor () -> Void)] = []
        voice.microphoneGate.scheduleExpiry = { _, fire in
            let task = Task<Void, Never> {}
            scheduled.append((task, fire))
            return task
        }

        input.startRecognitionForTesting(field: .remark)
        input.finishRecognitionForTesting(text: "带一瓶水")
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertTrue(scheduled[0].task.isCancelled, "正常停麦后定时要取消")

        input.startRecognitionForTesting(field: .remark)
        voice.speak("陪跑员已出发，正在前往出发地点。")
        scheduled[0].fire()

        XCTAssertEqual(voice.spokenHistoryForTesting, [], "上一次的定时不许打开这一次的闸")
        input.finishRecognitionForTesting(text: "带两瓶水")
        XCTAssertEqual(voice.spokenHistoryForTesting, ["陪跑员已出发，正在前往出发地点。"])
        voice.stop()
    }
}
