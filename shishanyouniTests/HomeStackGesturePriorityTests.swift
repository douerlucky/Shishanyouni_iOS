import SwiftUI
import Testing
import UIKit
@testable import shishanyouni

@MainActor
struct HomeStackGesturePriorityTests
{
    @Test("叠层保留两页，不再额外覆盖一层雾面材质")
    func keepsPagesWithoutMaterialOverlay() throws
    {
        let controller = HomeStackController()
        controller.loadViewIfNeeded()
        defer { controller.dismantle() }
        let views = controller.view.subviews
        #expect(views.count == 2)
        #expect(views.allSatisfy { !($0 is UIVisualEffectView) })
        #expect(views.first === controller.favorites.view)
        #expect(views.last === controller.catalog.view)
    }

    @Test("局部模糊共享轻度半径，回到首页后清零")
    func appearanceReturnsToClear()
    {
        let appearance = HomeStackAppearance()
        #expect(appearance.blurRadius == 0)
        appearance.update(progress: 0.5)
        #expect(appearance.blurRadius == 4)
        appearance.update(progress: 1)
        #expect(appearance.blurRadius == 8)
        appearance.update(progress: 0)
        #expect(appearance.blurRadius == 0)
    }

    @Test("首页等待叠层判断，不能与面板同时移动")
    func favoritesWaitForPanel() throws
    {
        let controller = HomeStackController()
        controller.loadViewIfNeeded()
        let scrollView = UIScrollView()
        controller.favoritesScrollView = scrollView
        let pan = try #require(controller.view.gestureRecognizers?.first as? UIPanGestureRecognizer)

        #expect(controller.gestureRecognizer(pan, shouldBeRequiredToFailBy: scrollView.panGestureRecognizer))
        #expect(!controller.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: scrollView.panGestureRecognizer))
    }

    @Test("全部功能内部仍可先滚到顶，再交给面板收回")
    func catalogKeepsEdgeHandoff() throws
    {
        let controller = HomeStackController()
        controller.loadViewIfNeeded()
        let scrollView = UIScrollView()
        controller.catalogScrollView = scrollView
        let pan = try #require(controller.view.gestureRecognizers?.first as? UIPanGestureRecognizer)

        #expect(!controller.gestureRecognizer(pan, shouldBeRequiredToFailBy: scrollView.panGestureRecognizer))
        #expect(controller.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: scrollView.panGestureRecognizer))
    }
}
