import SwiftUI
import UIKit

/// 两个常驻页面。普通滚动交给首页；第二次上拉只移动上层，不改首页位置。
@MainActor
final class HomeStackController: UIViewController, UIGestureRecognizerDelegate
{
    let favorites = UIHostingController(rootView: AnyView(EmptyView()))
    let catalog = UIHostingController(rootView: AnyView(EmptyView()))
    weak var favoritesScrollView: UIScrollView? {
        // 首页有两层滚动视图，导航栏跟随常用功能页，避免误选下方的全部功能面板。
        didSet { setContentScrollView(favoritesScrollView, for: .top) }
    }
    weak var catalogScrollView: UIScrollView?

    var onProgressChanged: ((CGFloat) -> Void)?
    /// 程序化/手势开合后回写 SwiftUI 绑定，用于「全部功能」按钮与 accessibilityAction（AC-4）。
    var onCatalogOpenChanged: ((Bool) -> Void)?
    private var reportedCatalogOpen: Bool?
    private var progressDisplayLink: CADisplayLink?
    private var animator: UIViewPropertyAnimator?
    private var progress: CGFloat = 0
    private var panelHeight: CGFloat = 0
    private var targetOpen = false
    private var dragStartProgress: CGFloat?
    private var dragStartTranslation: CGFloat = 0
    private var dragOriginOpen = false
    private var catalogPanEnabled: Bool?
    private var openingAllowedForTouch = false
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))

    var isCatalogOpen: Bool { targetOpen }

    /// 「全部功能」按钮 / VoiceOver accessibilityAction 的程序化开合入口。
    func setCatalogOpen(_ open: Bool, animated: Bool = true)
    {
        guard isViewLoaded, panelHeight > 0 else { return }
        if animated
        {
            settle(open: open)
        }
        else
        {
            stopAtVisiblePosition()
            targetOpen = open
            apply(progress: open ? 1 : 0)
            updateAccessibility()
        }
    }

    override func viewDidLoad()
    {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds = true
        for host in [favorites, catalog]
        {
            addChild(host)
            host.view.backgroundColor = .clear
            host.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: view.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            host.didMove(toParent: self)
        }
        catalog.view.accessibilityElementsHidden = true
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        view.addGestureRecognizer(pan)
    }

    deinit
    {
        progressDisplayLink?.invalidate()
    }

    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        guard panelHeight != view.bounds.height else { return }
        let wasAnimating = animator != nil
        let visibleProgress = stopAtVisiblePosition()
        panelHeight = view.bounds.height
        apply(progress: visibleProgress)
        if dragStartProgress != nil
        {
            dragStartProgress = visibleProgress
            dragStartTranslation = pan.translation(in: view).y
        }
        else if wasAnimating
        {
            settle(open: targetOpen)
        }
    }

    override func viewWillDisappear(_ animated: Bool)
    {
        super.viewWillDisappear(animated)
        finishImmediately()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool
    {
        let velocity = pan.velocity(in: view)
        guard abs(velocity.y) > abs(velocity.x), panelHeight > 0 else { return false }
        // 动画中允许任意方向重新接手，不等上一段动画跑完。
        return animator != nil || (targetOpen ? velocity.y > 0 : openingAllowedForTouch && velocity.y < 0)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
    {
        guard gestureRecognizer.state == .possible, gestureRecognizer.numberOfTouches == 0 else { return false }
        // 在按下时固定资格，不能等到 .began：那时 ScrollView 已经移动了一段。
        // 从中途滚到底的这一指始终只滚动，下一次按下才允许打开面板。
        if let scrollView = favoritesScrollView
        {
            let bottom = HomeStackGeometry.bottomOffset(
                contentHeight: scrollView.contentSize.height,
                viewportHeight: scrollView.bounds.height,
                topInset: scrollView.adjustedContentInset.top,
                bottomInset: scrollView.adjustedContentInset.bottom
            )
            openingAllowedForTouch = scrollView.contentOffset.y >= bottom - 1
        }
        else
        {
            openingAllowedForTouch = false
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool
    {
        // 全部功能内部滚到顶后仍可交接；首页不能与叠层同时滚动。
        other === catalogScrollView?.panGestureRecognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool
    {
        // 首页先等本手势判断方向：普通滚动会被放行，第二次上拉则只驱动叠层。
        // 在原生滚动开始前分配手势，不必在已经超滚后强行归位。
        other === favoritesScrollView?.panGestureRecognizer
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer)
    {
        let translation = pan.translation(in: view).y
        let velocity = pan.velocity(in: view).y
        switch pan.state
        {
        case .began, .changed:
            if dragStartProgress == nil
            {
                guard animator != nil || reachedHandoffEdge(velocity: velocity, translation: translation) else { return }
                beginDrag(translation: translation)
            }
            guard let dragStartProgress else { return }
            apply(progress: HomeStackGeometry.draggedProgress(
                from: dragStartProgress,
                translation: translation - dragStartTranslation,
                height: panelHeight
            ))
        case .ended:
            guard dragStartProgress != nil else { return }
            let open = HomeStackGeometry.shouldOpen(progress: progress, velocity: velocity)
            endDrag()
            settle(open: open)
        case .cancelled, .failed:
            guard dragStartProgress != nil else { return }
            let open = dragOriginOpen
            endDrag()
            settle(open: open)
        default:
            break
        }
    }

    private func reachedHandoffEdge(velocity: CGFloat, translation: CGFloat) -> Bool
    {
        if targetOpen
        {
            guard let scrollView = catalogScrollView else { return false }
            return velocity > 0 && scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top
        }
        guard velocity < 0 else { return false }
        // 门槛只看第二次上拉的手指位移，不再要求把首页拉出实际超滚量。
        return HomeStackGeometry.shouldBeginOpening(
            startedAtBottom: openingAllowedForTouch,
            upwardTravel: -translation
        )
    }

    private func beginDrag(translation: CGFloat)
    {
        var start = stopAtVisiblePosition()
        dragOriginOpen = targetOpen
        dragStartTranslation = translation

        let panelTop = (1 - start) * panelHeight
        if pan.location(in: view).y >= panelTop, let scrollView = catalogScrollView
        {
            // 首页已由手势优先级保持静止；这里只暂停面板内部的滚动。
            // 若内容已略微超出顶部，用同等面板位移承接，避免交接瞬移。
            let top = -scrollView.adjustedContentInset.top
            let overscroll = max(top - scrollView.contentOffset.y, 0)
            catalogPanEnabled = scrollView.panGestureRecognizer.isEnabled
            scrollView.panGestureRecognizer.isEnabled = false
            if overscroll > 0
            {
                scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: top), animated: false)
                start = max(start - overscroll / max(panelHeight, 1), 0)
            }
        }
        dragStartProgress = start
        apply(progress: start)
        favorites.view.accessibilityElementsHidden = false
        catalog.view.accessibilityElementsHidden = false
    }

    private func endDrag()
    {
        dragStartProgress = nil
        if let enabled = catalogPanEnabled
        {
            catalogPanEnabled = nil
            catalogScrollView?.panGestureRecognizer.isEnabled = enabled
        }
    }

    /// 读取屏幕上真正显示的位置，而不是动画已经写入的目标位置。
    @discardableResult
    private func stopAtVisiblePosition() -> CGFloat
    {
        guard let animator else { return progress }
        animator.pauseAnimation()
        let offset = catalog.view.layer.presentation()?.transform.m42 ?? catalog.view.transform.ty
        let visibleProgress = HomeStackGeometry.progress(offset: offset, height: panelHeight)
        animator.stopAnimation(true)
        self.animator = nil
        stopTrackingProgress()
        apply(progress: visibleProgress)
        return visibleProgress
    }

    private func apply(progress: CGFloat)
    {
        self.progress = progress
        catalog.view.transform = CGAffineTransform(translationX: 0, y: (1 - progress) * panelHeight)
        onProgressChanged?(progress)
    }

    /// 松手后跟随屏幕上实际显示的面板位置，不跟随已经写入的动画终值。
    private func publishVisibleProgress()
    {
        guard isViewLoaded else { return }
        if animator != nil
        {
            guard let layer = catalog.view.layer.presentation() else { return }
            onProgressChanged?(HomeStackGeometry.progress(offset: layer.transform.m42, height: panelHeight))
        }
        else
        {
            onProgressChanged?(progress)
        }
    }

    private func stopTrackingProgress()
    {
        progressDisplayLink?.invalidate()
        progressDisplayLink = nil
    }

    private func settle(open: Bool)
    {
        stopAtVisiblePosition()
        let destination: CGFloat = open ? 1 : 0
        let changedDestination = targetOpen != open
        targetOpen = open
        guard abs(progress - destination) > 0.001 else
        {
            apply(progress: destination)
            updateAccessibility()
            return
        }
        if changedDestination { UIImpactFeedbackGenerator(style: .light).impactOccurred() }

        let animator = UIViewPropertyAnimator(
            duration: UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.45,
            dampingRatio: 1
        ) { [weak self] in
            guard let self else { return }
            self.progress = destination
            self.catalog.view.transform = CGAffineTransform(translationX: 0, y: (1 - destination) * self.panelHeight)
        }
        // UIKit 默认允许中断和触摸；这里不禁用两层页面的交互。
        animator.addCompletion { [weak self] _ in
            guard let self else { return }
            self.animator = nil
            self.stopTrackingProgress()
            self.onProgressChanged?(destination)
            self.updateAccessibility()
        }
        self.animator = animator
        animator.startAnimation()
        // 仅在松手补间期间采样；只刷新两个模糊视图，不更新首页布局或滚动状态。
        let observer = ProgressFrameObserver()
        observer.controller = self
        let displayLink = CADisplayLink(target: observer, selector: #selector(ProgressFrameObserver.tick(_:)))
        progressDisplayLink = displayLink
        displayLink.add(to: .main, forMode: .common)
    }

    private func updateAccessibility()
    {
        favorites.view.accessibilityElementsHidden = targetOpen
        catalog.view.accessibilityElementsHidden = !targetOpen
        if reportedCatalogOpen != targetOpen
        {
            reportedCatalogOpen = targetOpen
            onCatalogOpenChanged?(targetOpen)
        }
    }

    func finishImmediately()
    {
        stopTrackingProgress()
        animator?.stopAnimation(true)
        animator = nil
        endDrag()
        guard isViewLoaded else { return }
        apply(progress: targetOpen ? 1 : 0)
        updateAccessibility()
    }

    func dismantle()
    {
        favoritesScrollView = nil
        onProgressChanged = nil
        onCatalogOpenChanged = nil
        finishImmediately()
    }

    /// DisplayLink 强持有 target，这里用弱引用避免它反过来留住页面。
    @MainActor
    private final class ProgressFrameObserver: NSObject
    {
        weak var controller: HomeStackController?

        @objc func tick(_ displayLink: CADisplayLink)
        {
            guard let controller else { displayLink.invalidate(); return }
            controller.publishVisibleProgress()
        }
    }
}
