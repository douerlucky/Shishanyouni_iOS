import Foundation

/// 首页叠层的几何换算；不持有手势、滚动或动画状态。
enum HomeStackGeometry
{
    static func progress(offset: CGFloat, height: CGFloat) -> CGFloat
    {
        min(max(1 - offset / max(height, 1), 0), 1)
    }

    static func draggedProgress(from progress: CGFloat, translation: CGFloat, height: CGFloat) -> CGFloat
    {
        min(max(progress - translation / max(height, 1), 0), 1)
    }

    /// Smoothstep：起止缓和、中段渐深；开合共用同一曲线，反向拖动不会跳变。
    static func blurProgress(_ progress: CGFloat) -> CGFloat
    {
        let p = min(max(progress, 0), 1)
        return p * p * (3 - 2 * p)
    }

    static func blurRadius(_ progress: CGFloat) -> CGFloat
    {
        // 沿用原版 8 pt 的上限，背景图案仍能辨认；不使用整层材质覆盖。
        8 * blurProgress(progress)
    }

    static func shouldOpen(progress: CGFloat, velocity: CGFloat) -> Bool
    {
        abs(velocity) > 650 ? velocity < 0 : progress >= 0.5
    }

    static func shouldBeginOpening(startedAtBottom: Bool, upwardTravel: CGFloat) -> Bool
    {
        startedAtBottom && upwardTravel >= 24
    }

    static func bottomOffset(
        contentHeight: CGFloat,
        viewportHeight: CGFloat,
        topInset: CGFloat,
        bottomInset: CGFloat
    ) -> CGFloat
    {
        max(-topInset, contentHeight - viewportHeight + bottomInset)
    }

}
