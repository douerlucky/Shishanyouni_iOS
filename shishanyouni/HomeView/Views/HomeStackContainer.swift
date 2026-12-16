import SwiftUI
import UIKit

/// 保留两层页面；UIKit 驱动面板，并将可见进度同步给局部模糊视图。
struct HomeStackContainer<FavoriteContent: View, AllFunctionsContent: View>: UIViewControllerRepresentable
{
    let appearance: HomeStackAppearance
    let favoriteContent: FavoriteContent
    let allFunctionsContent: AllFunctionsContent

    @AppStorage(PreferenceKey.enableLiquidGlassEffect) private var liquidGlassEnabled = true

    init(
        appearance: HomeStackAppearance,
        @ViewBuilder favoriteContent: () -> FavoriteContent,
        @ViewBuilder allFunctionsContent: () -> AllFunctionsContent
    )
    {
        self.appearance = appearance
        self.favoriteContent = favoriteContent()
        self.allFunctionsContent = allFunctionsContent()
    }

    func makeUIViewController(context: Context) -> HomeStackController
    {
        let controller = HomeStackController()
        controller.onProgressChanged = { appearance.update(progress: $0) }
        return controller
    }

    func updateUIViewController(_ controller: HomeStackController, context: Context)
    {
        // 保留 hosting controller 的身份与滚动位置；整体转发账号、通行证和主题环境。
        controller.favorites.rootView = AnyView(
            HomeStackBlurredContent(appearance: appearance)
            {
                favoritesPage(controller: controller)
            }
            .environment(\.self, context.environment)
        )
        controller.catalog.rootView = AnyView(
            catalogPage(controller: controller).environment(\.self, context.environment)
        )
    }

    static func dismantleUIViewController(_ controller: HomeStackController, coordinator: ())
    {
        controller.dismantle()
    }

    private func favoritesPage(controller: HomeStackController) -> some View
    {
        ScrollView(.vertical)
        {
            favoriteContent
                .background
                {
                    HomeScrollViewAnchor { [weak controller] in controller?.favoritesScrollView = $0 }
                }
        }
        .scrollIndicators(.hidden)
        .modifier(HomeStackScrollEdgeEffect())
        .overlay(alignment: .bottom)
        {
            cue("chevron.up", label: "向上拖动查看全部功能").padding(.bottom, 4)
        }
        .accessibilityIdentifier("homeFavoritesScroll")
    }

    private func catalogPage(controller: HomeStackController) -> some View
    {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return ScrollView(.vertical)
        {
            allFunctionsContent
                .padding(.top, 12)
                .background
                {
                    HomeScrollViewAnchor { [weak controller] in controller?.catalogScrollView = $0 }
                }
        }
        .scrollIndicators(.hidden)
        .modifier(HomeStackScrollEdgeEffect())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background
        {
            // 面板保持清晰；渐进模糊仅作用于它后面的首页。
            Color.clear.optionalLiquidGlass(
                enabled: liquidGlassEnabled,
                in: shape,
                fallback: Color(uiColor: .secondarySystemBackground).opacity(0.35)
            )
        }
        .clipShape(shape)
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .overlay(alignment: .top)
        {
            cue("chevron.down", label: "向下拖动返回常用功能").padding(.top, 18)
        }
    }

    private func cue(_ symbol: String, label: String) -> some View
    {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .optionalLiquidGlass(in: Capsule(), fallback: Color(uiColor: .secondarySystemBackground))
            .allowsHitTesting(false)
            .accessibilityLabel(label)
    }
}

/// 从内容背景定位外层 ScrollView，不会误选课程横向滚动或功能网格。
private struct HomeScrollViewAnchor: UIViewRepresentable
{
    let onResolve: (UIScrollView) -> Void

    func makeUIView(context: Context) -> AnchorView { AnchorView() }

    func updateUIView(_ view: AnchorView, context: Context)
    {
        view.onResolve = onResolve
        DispatchQueue.main.async { view.resolve() }
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: ())
    {
        view.onResolve = nil
    }

    final class AnchorView: UIView
    {
        var onResolve: ((UIScrollView) -> Void)?
        private weak var resolvedScrollView: UIScrollView?

        override func didMoveToWindow()
        {
            super.didMoveToWindow()
            resolve()
        }

        func resolve()
        {
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor
            {
                if let scrollView = view as? UIScrollView
                {
                    // 只初始化一次，不在时钟刷新时反复覆盖滚动配置。
                    if resolvedScrollView !== scrollView
                    {
                        scrollView.bounces = true
                        scrollView.alwaysBounceVertical = true
                        resolvedScrollView = scrollView
                    }
                    onResolve?(scrollView)
                    return
                }
                ancestor = view.superview
            }
        }
    }
}
