import Combine
import SwiftUI

/// 仅由两个模糊视图订阅，不让叠层动画逐帧重算整个首页。
final class HomeStackAppearance: ObservableObject
{
    @Published private(set) var blurRadius: CGFloat = 0

    func update(progress: CGFloat)
    {
        let radius = HomeStackGeometry.blurRadius(progress)
        guard radius != blurRadius else { return }
        // UIKit 已提供屏幕上的实际进度，这里不再追加一段追赶动画。
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { blurRadius = radius }
    }
}

/// 直接模糊原内容，保留透明度与背景图案，不叠加系统材质的雾面底色。
struct HomeStackBlurredContent<Content: View>: View
{
    @ObservedObject var appearance: HomeStackAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let content: Content

    init(appearance: HomeStackAppearance, @ViewBuilder content: () -> Content)
    {
        self.appearance = appearance
        self.content = content()
    }

    var body: some View
    {
        content.blur(radius: reduceTransparency ? 0 : appearance.blurRadius, opaque: false)
    }
}
