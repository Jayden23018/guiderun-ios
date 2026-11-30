import AVFoundation

// MARK: - 输入音量判定（纯函数）

/// 从 `SpeechInputService.swift` 挪出来的两个纯函数：那个文件已超长，#571 加闸时按 SwiftLint 棘轮拆出（#488）。
extension SpeechInputService {
    /// 抽成纯函数是为了能不睡 0.4 秒就断言这条规则。
    /// `startedAt == nil` 表示还没正式起听（`markRecognitionStarted` 未跑），一律不收。
    static func acceptsInputLevelSound(startedAt: Date?, now: Date) -> Bool {
        guard let startedAt else { return false }
        return now.timeIntervalSince(startedAt) >= inputWarmUpWindow
    }

    static func containsAudibleSpeech(in buffer: AVAudioPCMBuffer) -> Bool {
        guard let channelData = buffer.floatChannelData, buffer.frameLength > 0 else {
            return false
        }
        let frameLength = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        guard channelCount > 0 else { return false }

        var sum: Float = 0
        for channelIndex in 0..<channelCount {
            let samples = channelData[channelIndex]
            for frameIndex in 0..<frameLength {
                let sample = samples[frameIndex]
                sum += sample * sample
            }
        }
        let meanSquare = sum / Float(frameLength * channelCount)
        return sqrt(meanSquare) >= speechPowerThreshold
    }
}
