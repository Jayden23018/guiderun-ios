import AVFoundation

// MARK: - 录音期间的播报闸（#571）

/// 麦克风闸的状态。存在 `VoiceService.microphoneGate`（扩展里放不了存储属性）。
struct MicrophoneGateState {
    /// 麦克风开着（#571）。由 `SpeechInputService` 在开麦 / 停麦时设置，`nil` = 没在录音。
    ///
    /// 录音期间 App 自己发出的任何声音都会被录进转写，最坏是读回一张用户没说过的单（#558 卡死 1）。
    /// 所以这期间的播报一律先记进 `held`，停麦以后按先后念。
    /// 例外是警示与紧急求助：先停麦，再念（见 `VoiceService.holdForMicrophoneIfNeeded`）。
    var hold: MicrophoneHold?

    /// 到 `VoiceService.microphoneHoldLimit` 还没停麦就自己打开闸的定时任务。正常停麦时取消。
    ///
    /// 只靠「下一句播报进来时顺手检查」不够：录音异常中止、停麦回调没送到、之后又再没有播报时，
    /// 攒着的句子就永远不念了。
    var expiry: Task<Void, Never>?

    /// 起定时任务的办法。**测试可以替换**：真等 65 秒的用例跑不了，换成手动触发。
    var scheduleExpiry: (_ delay: TimeInterval, _ fire: @escaping @MainActor () -> Void) -> Task<Void, Never> = { delay, fire in
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            fire()
        }
    }

    /// 录音期间攒下的播报，先到先念。停麦后逐条送进合成器，一条念完才接下一条。
    ///
    /// 不进 `AnnouncementQueue`：那里同档只留最新的一条，而这里每一条都是用户还没听到的话，
    /// 替换就是丢。也不在停麦时一次性 `speak` 出去：同档后到的会切断先到的
    /// （记忆 `later-speak-silently-cuts-the-earlier-one`），一串只剩最后一句。
    var held: [HeldAnnouncement] = []

    /// 正在念的那条是停麦后补念的。补念期间（含最后一条）新来的同档句子排在后面，不切断它。
    var isPlayingHeld = false
}

/// 录音期间攒下的一条播报。`channel` 记它原本走哪条路，停麦后按原路送出。
///
/// 不声明 `Equatable`：本类方法跑在非隔离上下文里，而工程默认 MainActor 隔离会让合成的一致性带上隔离。
/// 需要比较的两处（去重、撤回求助）直接比字段。
struct HeldAnnouncement {
    enum Channel {
        /// 合成器 + 读屏通告（`speak`）。`essential` 原样带着，停麦后再判一次静音。
        case speech(essential: Bool)
        /// 只走读屏通告（`announce`）。
        case voiceOverOnly
    }

    let text: String
    let priority: AnnouncementPriority
    let channel: Channel
    let heldAt: Date
}

/// 谁开的麦。`owner` 是弱引用：开麦的一方被释放而没来得及停麦时，闸自己打开，不让 App 从此静音。
struct MicrophoneHold {
    /// 这一次开麦。定时到点时用它认人：到点的若是上一次开麦的定时，不许关掉这一次。
    let id = UUID()
    weak var owner: AnyObject?
    let openedAt: Date
    /// 停掉这次录音。只给紧急求助用。调用方保证同步停麦（见 `SpeechInputService.holdPlaybackWhileRecording`）。
    let interrupt: () -> Void
}

extension VoiceService {
    /// 麦克风最多算开着多久。录音自己 60 秒就停（`SpeechInputService.maximumRecognitionDuration`），
    /// 再多给 5 秒余量。超过还没收到停麦，就当停麦没送到：不这样兜底，App 会从那一刻起再也不出声。
    static var microphoneHoldLimit: TimeInterval { SpeechInputService.maximumRecognitionDuration + 5 }

    /// 开麦了。由 `SpeechInputService.markRecognitionStarted` 调。
    ///
    /// 此刻正在念的那句当场停下，排到攒下的最前面，停麦后整句重念：
    /// 不停的话它会被录进转写；停了不补，用户就只听到半句。
    func microphoneDidOpen(by owner: AnyObject, interrupt: @escaping () -> Void) {
        let hold = MicrophoneHold(owner: owner, openedAt: Date(), interrupt: interrupt)
        microphoneGate.hold = hold
        microphoneGate.expiry?.cancel()
        microphoneGate.expiry = microphoneGate.scheduleExpiry(Self.microphoneHoldLimit) { [weak self] in
            self?.expireMicrophoneHold(hold.id)
        }
        guard let currentPriority, let text = currentUtterance?.speechString else { return }
        microphoneGate.isPlayingHeld = false
        currentUtterance = nil
        self.currentPriority = nil
        currentDeadline = nil
        synthesizer.stopSpeaking(at: .immediate)
        markSpeaking(false)
        // 它已经过了静音判断，按「照念」带回来。
        microphoneGate.held.insert(
            HeldAnnouncement(text: text, priority: currentPriority, channel: .speech(essential: true), heldAt: Date()),
            at: 0
        )
    }

    /// 停麦了。由 `SpeechInputService.stopAudioRecognition` 在**最后**调：
    /// 停录提示与完成回调里同步发出的播报此时都已排进来，于是按发生的先后念。
    func microphoneDidClose(by owner: AnyObject) {
        guard let hold = microphoneGate.hold, hold.owner === owner else { return }
        openMicrophoneGate()
    }

    /// 定时到点：这一次开麦一直没收到停麦，当它已经停了。
    func expireMicrophoneHold(_ id: UUID) {
        guard microphoneGate.hold?.id == id else { return }
        openMicrophoneGate()
    }

    private func openMicrophoneGate() {
        microphoneGate.hold = nil
        microphoneGate.expiry?.cancel()
        microphoneGate.expiry = nil
        playNextWhenIdle(now: Date(), markIdleWhenEmpty: false)
    }

    /// 新来的一条要不要先攒着。返回 true = 已攒下（或已交给停麦后的续播），调用方直接返回。
    ///
    /// 三种情形：
    /// 1. 麦克风开着、低于警示档：攒下，停麦后再念。
    /// 2. 麦克风开着、是警示或紧急求助：**先停麦，再念**。走散、失联、求助都是安全事实
    ///    （AGENTS §6 的 `ESCORT_DISTANCE_ALERT` / `ESCORT_SIGNAL_LOST`），等用户说完（最长 60 秒）不可接受；
    ///    边录边念又会把它录成一张单。停麦走 `stopRecognition`，调用方照常收到完成回调，不会卡住。
    ///    排在已攒下的同档及更高档之后、其余各句之前。
    /// 3. 已停麦、攒下的还没念完：警示以下的新句子排到它们后面。否则同档后到的会切断正在补念的那句，
    ///    这一次切断是闸自己造成的（记忆 `later-speak-silently-cuts-the-earlier-one`）。
    ///    警示与求助照常走队列规则，该抢就抢 —— 和没在录音时一样。
    func holdForMicrophoneIfNeeded(_ announcement: HeldAnnouncement) -> Bool {
        releaseStaleMicrophoneHold(now: announcement.heldAt)
        if let hold = microphoneGate.hold {
            guard !(announcement.priority < .alert) else {
                appendHeld(announcement)
                return true
            }
            let index = microphoneGate.held.firstIndex { $0.priority < announcement.priority } ?? microphoneGate.held.endIndex
            microphoneGate.held.insert(announcement, at: index)
            hold.interrupt()
            if microphoneGate.hold == nil { return true }
            // 停不下来（没有人接这个回调）：宁可录进去，也要让用户立刻听到。
            if index < microphoneGate.held.endIndex,
               microphoneGate.held[index].heldAt == announcement.heldAt,
               microphoneGate.held[index].text == announcement.text {
                microphoneGate.held.remove(at: index)
            }
            return false
        }
        guard !microphoneGate.held.isEmpty || microphoneGate.isPlayingHeld,
              announcement.priority < .alert else { return false }
        appendHeld(announcement)
        playNextWhenIdle(now: announcement.heldAt, markIdleWhenEmpty: false)
        return true
    }

    /// 逐字相同的一句只留一条：轮询会把同一句状态反复送进来，录音结束后念两遍就是重复。
    private func appendHeld(_ announcement: HeldAnnouncement) {
        guard !microphoneGate.held.contains(where: {
            $0.text == announcement.text && $0.priority == announcement.priority
                && Self.sameChannel($0.channel, announcement.channel)
        }) else { return }
        microphoneGate.held.append(announcement)
    }

    private static func sameChannel(_ lhs: HeldAnnouncement.Channel, _ rhs: HeldAnnouncement.Channel) -> Bool {
        switch (lhs, rhs) {
        case (.voiceOverOnly, .voiceOverOnly): return true
        case let (.speech(left), .speech(right)): return left == right
        default: return false
        }
    }

    private func releaseStaleMicrophoneHold(now: Date) {
        guard let hold = microphoneGate.hold else { return }
        guard hold.owner == nil
            || now.timeIntervalSince(hold.openedAt) > Self.microphoneHoldLimit else { return }
        openMicrophoneGate()
    }

    /// 合成器空下来以后接谁。**`AnnouncementQueue` 的出口与停麦后的续播都只从这里走**，
    /// 所以麦克风开着时队列里排着的也出不来。
    ///
    /// 攒下的和队列里的按优先级比：队列里有更高档的（例如录音前就排着的警示）先念，同档及以下先念攒下的。
    /// 读屏通告没有「念完了」的回调，送出去就接着看下一条。
    func playNextWhenIdle(now: Date, markIdleWhenEmpty: Bool) {
        guard currentPriority == nil, microphoneGate.hold == nil else {
            if markIdleWhenEmpty, currentPriority == nil { markSpeaking(false) }
            return
        }
        while true {
            if let held = microphoneGate.held.first,
               queue.highestPendingPriority.map({ !(held.priority < $0) }) ?? true {
                microphoneGate.held.removeFirst()
                if deliverHeld(held, now: now) { return }
                continue
            }
            if let next = queue.next(now: now, isCallActive: isCallActive()) {
                play(next)
                return
            }
            guard !microphoneGate.held.isEmpty else { break }
        }
        if markIdleWhenEmpty { markSpeaking(false) }
    }

    /// 把攒下的一条按原路送出。返回 true = 合成器开始念了（之后由 `finish` 接下一条）。
    ///
    /// 静音、通话、每公里过期三条规则在**送出这一刻**再判一次：录音期间可能接起了电话，
    /// 每公里那句也可能已经过了 10 秒（`AnnouncementQueue.perKilometerMaxQueueAge`，过期的里程比没有更糟）。
    private func deliverHeld(_ held: HeldAnnouncement, now: Date) -> Bool {
        let callActive = isCallActive()
        switch held.channel {
        case .voiceOverOnly:
            if AnnouncementQueue.allowsAnnouncement(held.priority, speaking: nil, isCallActive: callActive) {
                postVoiceOverAnnouncement(held.text, queued: true)
            }
            return false
        case .speech(let essential):
            if held.priority == .perKilometer,
               now.timeIntervalSince(held.heldAt) > AnnouncementQueue.perKilometerMaxQueueAge {
                return false
            }
            if !essential, held.priority < .alert, isRoutineSpeechSilenced() {
                if !callActive { postVoiceOverAnnouncement(held.text, queued: true) }
                return false
            }
            guard !callActive || AnnouncementQueue.isAllowedDuringCall(held.priority) else { return false }
            play(PendingAnnouncement(text: held.text, priority: held.priority, enqueuedAt: held.heldAt))
            microphoneGate.isPlayingHeld = true
            return true
        }
    }
}
