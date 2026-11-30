import Foundation

// MARK: - 录音期间的播报闸（#571）

/// `playbackGate` 由 `blindRunApp` 在启动时接上（`prepareForPlaybackAtLaunch(playbackGate:)`）；
/// 没接（预览、单测）就不拦。规则在 `SpeechService+MicrophoneGate.swift`。
extension SpeechInputService {
    /// 开麦后让 App 自己的播报先攒着，停麦再念。放在起听成功的共同出口 `markRecognitionStarted` 里，
    /// 生产路径与测试替身都经过这里。
    ///
    /// 求助插话时闸会调回来停麦，走 `stopRecognition`：调用方照常收到完成回调，语音向导不会卡住。
    /// 这一步要**同步**：闸紧接着看麦克风关没关，没关就当场念求助（宁可录进去）。
    /// 播报的调用点都在主线程；万一不在，就派回主线程停，这一次求助先照念。
    func holdPlaybackWhileRecording() {
        playbackGate?.microphoneDidOpen(by: self) { [weak self] in
            guard Thread.isMainThread else {
                DispatchQueue.main.async { self?.stopRecognition() }
                return
            }
            MainActor.assumeIsolated { self?.stopRecognition() }
        }
    }

    /// 停麦后放开播报。没开过（或开的不是本实例）时闸自己不理会。
    func releasePlaybackHold() {
        playbackGate?.microphoneDidClose(by: self)
    }
}
