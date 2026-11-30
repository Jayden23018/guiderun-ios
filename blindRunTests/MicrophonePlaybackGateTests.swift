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
        addTeardownBlock { @MainActor in RecordingCue.observerForTesting = nil }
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
}
