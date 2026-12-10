import CoreLocation
import MAMapKit
import UIKit

// MARK: - 跑步四屏地图的实时动效（#1111）：对方的点平滑移动、自己的蓝点带朝向

/// 对方的点收到新位置时怎么走过去。纯逻辑，单测 `MapLiveMotionTests`。
///
/// 做法参照高德打车 demo（amap-demo/iOS-trip）：每来一个点就 `addMoveAnimationWithKeyCoordinates`，时长取上报间隔。
/// 这里取间隔的 0.9 倍，让上一段在下一个点到之前走完、不叠队列。
enum PeerMarkerMotion: Equatable {
    case animate(duration: CGFloat)
    case jump

    /// 断了这么久再来的点直接跳过去：期间人去了哪儿不知道，画一条直线走过去是编的。取对方位置的新鲜度门槛。
    static let maximumGap: TimeInterval = LiveEscortSessionCoordinator.peerFreshness
    /// 一次挪这么远直接跳。5 秒 300 米 ≈ 时速 216 公里，只会是定位漂移或换了定位来源；滑过去反而像在「飞」。
    static let maximumAnimatedDistance: CLLocationDistance = 300
    static let duration = CGFloat(LiveEscortSessionCoordinator.reportInterval * 0.9)

    static func decide(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        sinceLastPoint: TimeInterval,
        reduceMotion: Bool
    ) -> PeerMarkerMotion {
        guard !reduceMotion, sinceLastPoint <= maximumGap,
              DistanceCalculator.distance(from: from, to: to) <= maximumAnimatedDistance else { return .jump }
        return .animate(duration: duration)
    }
}

/// 自己的蓝点指哪个方向（负责人 2026-12-10 定）：跑动且 GPS 方向准时用移动方向；站着、慢走时用手机罗盘。
/// 跑步时手机绑在臂包里，罗盘朝向不等于跑的方向。纯逻辑，单测 `MapLiveMotionTests`。
enum UserHeadingSource {
    /// 比快走（约 1.3 米/秒）快一点。到这个速度 GPS 的移动方向才稳定。
    static let minimumCourseSpeed: CLLocationSpeed = 1.5
    /// 移动方向的误差上限（度）。
    static let maximumCourseAccuracy: CLLocationDirectionAccuracy = 30

    /// `nil` = 两样都拿不到，蓝点不画方向。
    ///
    /// 误差为负（未知）不否掉移动方向：高德的 `userLocation.location` 是它换成 GCJ-02 后新建的 `CLLocation`，
    /// 可能没带 `courseAccuracy`；那样一律当未知会让跑步时永远退回罗盘。方向本身为负才算无效。
    static func direction(location: CLLocation?, compass: CLLocationDirection?) -> CLLocationDirection? {
        if let location, location.speed >= minimumCourseSpeed, location.course >= 0,
           location.courseAccuracy <= maximumCourseAccuracy {
            return location.course
        }
        return compass
    }
}

/// 自己的蓝点：圆点 + 一片朝前的扇形。只在跑步四屏打开（`AMapContainer.showsLiveMotion`），别的地图仍用高德默认蓝点。
///
/// 自己持有罗盘，罗盘每变 3° 直接转视图，不经 SwiftUI —— 否则每一下都要重算整页抽屉。
/// 高德自带的朝向扇形只在地图跟着朝向转（`FollowWithHeading`）时出现，而这四屏的地图要正北朝上、同时框住双方，所以自己画。
@MainActor
final class UserHeadingIndicator: NSObject {
    static let reuseID = "AidRunUserHeading"
    /// 用到才建：每张地图的 Coordinator 都有一个本对象，没开动效的地图不该各带一个定位管理器。
    private lazy var manager = CLLocationManager()
    private var isActive = false
    private var compass: CLLocationDirection?
    private var lastLocation: CLLocation?
    private weak var mapView: MAMapView?
    private weak var view: MAAnnotationView?

    func setActive(_ active: Bool, on mapView: MAMapView) {
        self.mapView = mapView
        guard active != isActive else { return }
        isActive = active
        if active, CLLocationManager.headingAvailable() {
            manager.delegate = self
            manager.headingFilter = HeadingFilter.minimumChange
            manager.startUpdatingHeading()
        } else {
            manager.stopUpdatingHeading()
            compass = nil
            applyRotation()
        }
    }

    func annotationView(for annotation: MAAnnotation, on mapView: MAMapView) -> MAAnnotationView? {
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.reuseID)
            ?? MAAnnotationView(annotation: annotation, reuseIdentifier: Self.reuseID)
        view?.annotation = annotation
        view?.canShowCallout = false
        self.view = view
        applyRotation()
        return view
    }

    func updateLocation(_ location: CLLocation?) {
        lastLocation = location
        applyRotation()
    }

    private func applyRotation() {
        guard let view else { return }
        let direction = isActive ? UserHeadingSource.direction(location: lastLocation, compass: compass) : nil
        view.image = direction == nil ? Self.dotImage : Self.headingImage
        let degrees = (direction ?? 0) - Double(mapView?.rotationDegree ?? 0)
        view.transform = CGAffineTransform(rotationAngle: CGFloat(degrees * .pi / 180))
    }

    // MARK: - 图形（与高德默认蓝点同色）

    private static let canvas: CGFloat = 56
    private static let dotDiameter: CGFloat = 18
    private static let ringWidth: CGFloat = 3

    private static let dotImage = render(withCone: false)
    private static let headingImage = render(withCone: true)

    private static func render(withCone: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: canvas, height: canvas)).image { context in
            let center = CGPoint(x: canvas / 2, y: canvas / 2)
            if withCone {
                // 朝上（正北）的 70° 扇形，视图再按方向整体旋转。
                let cone = UIBezierPath()
                cone.move(to: center)
                cone.addArc(withCenter: center, radius: canvas / 2, startAngle: -.pi / 2 - 0.61, endAngle: -.pi / 2 + 0.61, clockwise: true)
                cone.close()
                UIColor.systemBlue.withAlphaComponent(0.3).setFill()
                cone.fill()
            }
            let outer = dotDiameter + ringWidth * 2
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: center.x - outer / 2, y: center.y - outer / 2, width: outer, height: outer))
            UIColor.systemBlue.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: center.x - dotDiameter / 2, y: center.y - dotDiameter / 2, width: dotDiameter, height: dotDiameter))
        }
    }
}

extension UserHeadingIndicator: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        // 与 `MeetHeadingProvider` 同一口径：负精度 = 未校准，丢掉；真北拿不到退回磁北。
        guard newHeading.headingAccuracy >= 0 else { return }
        let raw = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            guard self.isActive, let next = HeadingFilter.next(previous: self.compass, raw: raw) else { return }
            self.compass = next
            self.applyRotation()
        }
    }
}
