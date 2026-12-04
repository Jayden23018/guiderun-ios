import Foundation

// 从 `LiveEscortSessionCoordinator.swift` 原样搬出：那个文件超长，只许变短（`scripts/swiftlint-ratchet.mjs`）。
extension LiveEscortSessionCoordinator {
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
}
