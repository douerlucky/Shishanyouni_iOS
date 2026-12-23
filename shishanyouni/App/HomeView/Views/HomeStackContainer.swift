import SwiftUI
import UIKit

/// 保留两层页面；UIKit 驱动面板，并将可见进度同步给局部模糊视图。
struct HomeStackContainer<FavoriteContent: View, AllFunctionsContent: View>: UIViewControllerRepresentable
{
    let appearance: HomeStackAppearance
    /// 由「全部功能」按钮 / accessibilityAction 驱动的开合状态（AC-4）。
    @Binding var isCatalogOpen: Bool
    let favoriteContent: FavoriteContent
    let allFunctionsContent: AllFunctionsContent


    init(
        appearance: HomeStackAppearance,
        isCatalogOpen: Binding<Bool>,
        @ViewBuilder favoriteContent: () -> FavoriteContent,
        @ViewBuilder allFunctionsContent: () -> AllFunctionsContent
    )
    {
        self.appearance = appearance
        self._isCatalogOpen = isCatalogOpen
        self.favoriteContent = favoriteContent()
        self.allFunctionsContent = allFunctionsContent()
    }

    final class Coordinator
    {
        var isCatalogOpen: Binding<Bool>

        init(isCatalogOpen: Binding<Bool>)
        {
            self.isCatalogOpen = isCatalogOpen
        }
    }

    func makeCoordinator() -> Coordinator
    {
        Coordinator(isCatalogOpen: $isCatalogOpen)
    }

    func makeUIViewController(context: Context) -> HomeStackController
    {
        let controller = HomeStackController()
        controller.onProgressChanged = { appearance.update(progress: $0) }
        controller.onCatalogOpenChanged = { [weak coordinator = context.coordinator] isOpen in
            coordinator?.isCatalogOpen.wrappedValue = isOpen
        }
        return controller
    }

    func updateUIViewController(_ controller: HomeStackController, context: Context)
    {
        context.coordinator.isCatalogOpen = $isCatalogOpen
        if controller.isCatalogOpen != isCatalogOpen
        {
            controller.setCatalogOpen(isCatalogOpen)
        }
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
        .accessibilityAction(named: Text("展开全部功能"))
        {
            isCatalogOpen = true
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
        .accessibilityAction(named: Text("收起全部功能"))
        {
            isCatalogOpen = false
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
