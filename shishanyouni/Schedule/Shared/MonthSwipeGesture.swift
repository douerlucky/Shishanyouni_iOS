import SwiftUI
import UIKit

/// 日程和校历使用同一套月份切换手势：左滑下个月，右滑上个月。
struct MonthSwipeGesture: ViewModifier
{
    let onSwipe: (Int) -> Void

    @ViewBuilder
    func body(content: Content) -> some View
    {
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalMonthPan(onSwipe: onSwipe))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 28).onEnded { value in
                    guard abs(value.translation.width) > 48,
                          abs(value.translation.width) > abs(value.translation.height) * 1.25 else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onSwipe(value.translation.width < 0 ? 1 : -1)
                }
            )
        }
    }
}

/// 先判断方向再识别横向滑动，让纵向手势交给外层 ScrollView。
@available(iOS 18.0, *)
private struct HorizontalMonthPan: UIGestureRecognizerRepresentable
{
    let onSwipe: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer
    {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = false
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context)
    {
        guard recognizer.state == .ended else { return }
        let movement = recognizer.translation(in: recognizer.view)
        guard abs(movement.x) > 48, abs(movement.x) > abs(movement.y) * 1.25 else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onSwipe(movement.x < 0 ? 1 : -1)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate
    {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool
        {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let movement = pan.translation(in: pan.view)
            return abs(movement.x) > abs(movement.y) * 1.25
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool { true }
    }
}

extension View
{
    func monthSwipe(_ onSwipe: @escaping (Int) -> Void) -> some View
    {
        modifier(MonthSwipeGesture(onSwipe: onSwipe))
    }
}

