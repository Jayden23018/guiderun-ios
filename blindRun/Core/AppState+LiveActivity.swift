import Foundation

// 锁屏实时活动接后端推送的装配（backend#950，契约在后端 `docs/live-activity.md`）。

extension AppState {
    /// `init` 里调一次。上传都用 provider 形态：环境可以在运行时切换，必须打当下那一个。
    func wireLiveActivityPush() {
        if #available(iOS 16.2, *) {
            GuideRunActivityController.shared.tokenUploader = { [weak self] orderID, hexToken in
                guard let self else { throw CancellationError() }
                try await self.orders.registerLiveActivityToken(hexToken, orderId: orderID)
            }
            BlindOrderActivityController.shared.tokenUploader = { [weak self] orderID, hexToken in
                guard let self else { throw CancellationError() }
                try await self.orders.registerBlindLiveActivityToken(hexToken, orderId: orderID)
            }
            // 从启动就盯：后端远程起的卡会在后台唤醒 App 交 token。
            GuideRunActivityController.shared.startWatchingSystem()
            BlindOrderActivityController.shared.startWatchingSystem()
        }
        // push-to-start token。换角色时 `activeRole` 的 didSet 会再调一次 `reportIfNeeded`（盲人卡 / 陪跑员卡换一种传）。
        LiveActivityPushToStartReporter.shared.upload = { [weak self] deviceToken, startToken in
            guard let self else { throw CancellationError() }
            try await self.auth.registerLiveActivityStartToken(deviceToken: deviceToken, pushToStartToken: startToken)
        }
        LiveActivityPushToStartReporter.shared.context = { [weak self] in self?.liveActivityStartTokenContext() }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            LiveActivityPushToStartReporter.shared.startObserving()
        }
    }

    /// push-to-start token 上传要带的账号与设备。没登录、没定角色、还没拿到 APNs device token 时为 nil，不传。
    func liveActivityStartTokenContext() -> LiveActivityPushToStartReporter.Context? {
        guard isLoggedIn, let userId, let activeRole,
              let deviceToken = pushNotificationsManager?.boundDeviceToken else { return nil }
        return LiveActivityPushToStartReporter.Context(
            deviceToken: deviceToken,
            userID: userId,
            role: activeRole,
            environment: currentEnvironment.rawValue
        )
    }
}
