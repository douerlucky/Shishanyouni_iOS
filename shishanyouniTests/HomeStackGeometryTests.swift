import Foundation

#if !HOME_STACK_OFFLINE_TESTS
import Testing
@testable import shishanyouni

struct HomeStackGeometryTests
{
    @Test(arguments: HomeStackGeometryScenario.allCases)
    func geometry(scenario: HomeStackGeometryScenario) throws
    {
        try scenario.verify()
    }
}
#endif

enum HomeStackGeometryScenario: String, CaseIterable
{
    case progressEndpoints
    case progressClamps
    case progressWithZeroHeight
    case interruptedDragContinues
    case dragClamps
    case dragWithZeroHeight
    case blurEndpointsAndClamps
    case blurIsNonlinear
    case blurIsMonotonic
    case blurReversesContinuously
    case blurRadiusStaysLight
    case slowReleaseThreshold
    case exactVelocityThreshold
    case fastReverseRelease
    case longContentBottom
    case shortContentBottom
    case contentWithInsets
    case emptyContentBottom
    case scrollingToBottomCannotOpen
    case nextPullFromBottomCanOpen
    case residualBounceCannotOpen
    case bottomPositionWithInsets

    func verify() throws
    {
        switch self
        {
        case .progressEndpoints:
            try equal(HomeStackGeometry.progress(offset: 600, height: 600), 0)
            try equal(HomeStackGeometry.progress(offset: 300, height: 600), 0.5)
            try equal(HomeStackGeometry.progress(offset: 0, height: 600), 1)

        case .progressClamps:
            try equal(HomeStackGeometry.progress(offset: 800, height: 600), 0)
            try equal(HomeStackGeometry.progress(offset: -100, height: 600), 1)

        case .progressWithZeroHeight:
            try equal(HomeStackGeometry.progress(offset: 0, height: 0), 1)
            try equal(HomeStackGeometry.progress(offset: 0.5, height: 0), 0.5)
            try equal(HomeStackGeometry.progress(offset: 2, height: -20), 0)

        case .interruptedDragContinues:
            let visibleProgress = HomeStackGeometry.progress(offset: 390, height: 600)
            try equal(visibleProgress, 0.35)
            try equal(HomeStackGeometry.draggedProgress(from: visibleProgress, translation: 0, height: 600), visibleProgress)
            let openingProgress = HomeStackGeometry.draggedProgress(from: visibleProgress, translation: -120, height: 600)
            try equal(openingProgress, 0.55)
            try equal(HomeStackGeometry.draggedProgress(from: openingProgress, translation: 60, height: 600), 0.45)

        case .dragClamps:
            try equal(HomeStackGeometry.draggedProgress(from: 0.3, translation: 500, height: 600), 0)
            try equal(HomeStackGeometry.draggedProgress(from: 0.7, translation: -500, height: 600), 1)

        case .dragWithZeroHeight:
            try equal(HomeStackGeometry.draggedProgress(from: 0.5, translation: 0, height: 0), 0.5)
            try equal(HomeStackGeometry.draggedProgress(from: 0.5, translation: -1, height: 0), 1)
            try equal(HomeStackGeometry.draggedProgress(from: 0.5, translation: 1, height: -20), 0)

        case .blurEndpointsAndClamps:
            try equal(HomeStackGeometry.blurProgress(-0.2), 0)
            try equal(HomeStackGeometry.blurProgress(0), 0)
            try equal(HomeStackGeometry.blurProgress(1), 1)
            try equal(HomeStackGeometry.blurProgress(1.2), 1)

        case .blurIsNonlinear:
            try equal(HomeStackGeometry.blurProgress(0.25), 0.15625)
            try equal(HomeStackGeometry.blurProgress(0.5), 0.5)
            try equal(HomeStackGeometry.blurProgress(0.75), 0.84375)

        case .blurIsMonotonic:
            var previous: CGFloat = 0
            for step in 0...100
            {
                let blur = HomeStackGeometry.blurProgress(CGFloat(step) / 100)
                try require(blur >= previous && blur <= 1)
                previous = blur
            }

        case .blurReversesContinuously:
            let visibleProgress = HomeStackGeometry.progress(offset: 390, height: 600)
            let resumed = HomeStackGeometry.draggedProgress(from: visibleProgress, translation: 0, height: 600)
            try equal(HomeStackGeometry.blurProgress(resumed), HomeStackGeometry.blurProgress(visibleProgress))
            for step in 0...100
            {
                let p = CGFloat(step) / 100
                try equal(HomeStackGeometry.blurProgress(p), 1 - HomeStackGeometry.blurProgress(1 - p))
            }

        case .blurRadiusStaysLight:
            try equal(HomeStackGeometry.blurRadius(-1), 0)
            try equal(HomeStackGeometry.blurRadius(0.25), 1.25)
            try equal(HomeStackGeometry.blurRadius(0.5), 4)
            try equal(HomeStackGeometry.blurRadius(1), 8)
            try equal(HomeStackGeometry.blurRadius(2), 8)

        case .slowReleaseThreshold:
            try require(!HomeStackGeometry.shouldOpen(progress: 0.499, velocity: 0))
            try require(HomeStackGeometry.shouldOpen(progress: 0.5, velocity: 0))
            try require(HomeStackGeometry.shouldOpen(progress: 0.501, velocity: 0))

        case .exactVelocityThreshold:
            try require(!HomeStackGeometry.shouldOpen(progress: 0.25, velocity: -650))
            try require(HomeStackGeometry.shouldOpen(progress: 0.75, velocity: 650))
            try require(HomeStackGeometry.shouldOpen(progress: 0.25, velocity: -650.01))
            try require(!HomeStackGeometry.shouldOpen(progress: 0.75, velocity: 650.01))

        case .fastReverseRelease:
            // 已接近展开时快速向下改为关闭；接近关闭时快速向上改为展开。
            try require(!HomeStackGeometry.shouldOpen(progress: 0.95, velocity: 900))
            try require(HomeStackGeometry.shouldOpen(progress: 0.05, velocity: -900))

        case .longContentBottom:
            try equal(bottom(contentHeight: 1200), 600)

        case .shortContentBottom:
            try equal(bottom(contentHeight: 200), 0)

        case .contentWithInsets:
            try equal(bottom(contentHeight: 1200, topInset: 44, bottomInset: 34), 634)
            try equal(bottom(contentHeight: 200, topInset: 44, bottomInset: 34), -44)
            // 内容不足一屏，但加上 inset 后仍存在真实的底部滚动距离。
            try equal(bottom(contentHeight: 570, topInset: 44, bottomInset: 34), 4)

        case .emptyContentBottom:
            try equal(bottom(contentHeight: 0), 0)

        case .scrollingToBottomCannotOpen:
            // 手指从中间开始，同一次拖动的距离再长也不能打开。
            for distance: CGFloat in [24, 80, 300]
            {
                try require(!HomeStackGeometry.shouldBeginOpening(
                    startedAtBottom: false, upwardTravel: distance
                ))
            }

        case .nextPullFromBottomCanOpen:
            // 无需改变首页 offset，仅凭第二次上拉的手指位移触发。
            try require(!HomeStackGeometry.shouldBeginOpening(startedAtBottom: true, upwardTravel: 23))
            try require(HomeStackGeometry.shouldBeginOpening(startedAtBottom: true, upwardTravel: 24))

        case .residualBounceCannotOpen:
            // 上次回弹还在，也需要这次新手势真正上拉；轻触和下拉不能打开。
            for travel: CGFloat in [-40, 0, 10, 23]
            {
                try require(!HomeStackGeometry.shouldBeginOpening(
                    startedAtBottom: true, upwardTravel: travel
                ))
            }

        case .bottomPositionWithInsets:
            try equal(HomeStackGeometry.bottomOffset(contentHeight: 1200, viewportHeight: 600, topInset: 44, bottomInset: 34), 634)
            try equal(HomeStackGeometry.bottomOffset(contentHeight: 200, viewportHeight: 600, topInset: 44, bottomInset: 34), -44)
        }
    }

    private func bottom(contentHeight: CGFloat, topInset: CGFloat = 0, bottomInset: CGFloat = 0) -> CGFloat
    {
        HomeStackGeometry.bottomOffset(
            contentHeight: contentHeight,
            viewportHeight: 600,
            topInset: topInset,
            bottomInset: bottomInset
        )
    }

    private func equal(_ actual: CGFloat, _ expected: CGFloat) throws
    {
        try require(abs(actual - expected) < 0.000_001)
    }

    private func require(_ condition: Bool) throws
    {
        if !condition { throw HomeStackGeometryFailure(scenario: rawValue) }
    }
}

private struct HomeStackGeometryFailure: Error
{
    let scenario: String
}

#if HOME_STACK_OFFLINE_TESTS
@main
struct HomeStackGeometryOfflineRunner
{
    static func main() throws
    {
        for scenario in HomeStackGeometryScenario.allCases
        {
            try scenario.verify()
            print("PASS \(scenario.rawValue)")
        }
        print("Home stack geometry: \(HomeStackGeometryScenario.allCases.count) passed")
    }
}
#endif
