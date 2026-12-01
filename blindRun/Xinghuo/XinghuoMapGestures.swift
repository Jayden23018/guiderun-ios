import SwiftUI
import UIKit

/// 本市 / 全国地图的手势：单指拖动、双指缩放、轻点选区或省（负责人 2026-11-30 真机反馈「不能拖」，backend#378）。
///
/// 用 UIKit 的手势识别器，不用 SwiftUI 手势：双指缩放要知道两指中间在哪（iOS 16 的 `MagnificationGesture` 不给位置），
/// 轻点在手指移动后自动作废、并等拖动判定失败才算（`require(toFail:)`），拖动不会误触发选中。
/// 叠在 Canvas 上面；整层地图对读屏隐藏，信息在摘要句和排行里。
struct XinghuoMapGestures: UIViewRepresentable {
    /// 这一次回调比上一次多拖了多少点。
    let onPan: (CGSize) -> Void
    /// 这一次回调比上一次多缩放了几倍，和两指中间的位置。
    let onPinch: (Double, CGPoint) -> Void
    let onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.require(toFail: pan)
        pan.delegate = context.coordinator
        pinch.delegate = context.coordinator
        [pan, pinch, tap].forEach(view.addGestureRecognizer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: XinghuoMapGestures

        init(parent: XinghuoMapGestures) {
            self.parent = parent
        }

        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .began || recognizer.state == .changed, let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view)
            recognizer.setTranslation(.zero, in: view)
            parent.onPan(CGSize(width: translation.x, height: translation.y))
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard recognizer.state == .began || recognizer.state == .changed, let view = recognizer.view else { return }
            let scale = recognizer.scale
            recognizer.scale = 1
            parent.onPinch(Double(scale), recognizer.location(in: view))
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onTap(recognizer.location(in: view))
        }

        /// 只让拖和捏同时认：两指捏的时候挪动，地图跟着两指中间走。轻点不参与，靠 `require(toFail: pan)` 等拖动判定失败。
        nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            let pair = [gestureRecognizer, other]
            return pair.contains { $0 is UIPanGestureRecognizer } && pair.contains { $0 is UIPinchGestureRecognizer }
        }
    }
}

/// 地图右下角的镜头按钮。样式和「陪跑员 / 跑者」胶囊一样；盲人端可点高度 64pt。
/// - `reset`：拖过、缩放过、看过全国之后出现，地图回到刚打开时的画面；
/// - `wholeNation`：全国一档刚打开只框住有人的那一片，点它缩小到整个中国。
struct XinghuoCameraButton: View {
    enum Kind {
        case reset
        case wholeNation
    }

    let kind: Kind
    let hitHeight: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: kind == .reset ? "scope" : "arrow.up.left.and.arrow.down.right")
                    .accessibilityHidden(true)
                Text(kind == .reset ? XinghuoCopy.resetCameraButton : XinghuoCopy.wholeNationButton)
            }
            .font(.footnote.weight(.semibold))
            .foregroundColor(AppColors.Flow.primaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(AppColors.Flow.surface).flowCardShadow())
            .frame(minHeight: hitHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(kind == .reset ? XinghuoCopy.resetCameraHint : XinghuoCopy.wholeNationHint)
        .accessibilityIdentifier(kind == .reset ? "xinghuoResetCamera" : "xinghuoWholeNation")
    }
}

/// 标题区下沿、卡片上沿在屏幕上的位置（全局坐标）。地图的可见区域夹在这两者之间（`XinghuoRegionLayout.mapRect`）。
struct XinghuoLayoutEdges: Equatable {
    var headerBottom: CGFloat?
    var cardTop: CGFloat?
}

struct XinghuoLayoutEdgesKey: PreferenceKey {
    static let defaultValue = XinghuoLayoutEdges()

    static func reduce(value: inout XinghuoLayoutEdges, nextValue: () -> XinghuoLayoutEdges) {
        let next = nextValue()
        value.headerBottom = next.headerBottom ?? value.headerBottom
        value.cardTop = next.cardTop ?? value.cardTop
    }
}

extension View {
    /// 把这块的上沿或下沿报给 `XinghuoLayoutEdgesKey`。
    func reportsXinghuoEdge(_ edge: WritableKeyPath<XinghuoLayoutEdges, CGFloat?>, top: Bool) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: XinghuoLayoutEdgesKey.self, value: {
                var edges = XinghuoLayoutEdges()
                let frame = proxy.frame(in: .global)
                edges[keyPath: edge] = top ? frame.minY : frame.maxY
                return edges
            }())
        })
    }
}
