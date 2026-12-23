import Combine
import SwiftUI
import UIKit

// 首页职责：
// 1. 在 allFeatures 定义所有入口及其跳转动作；
// 2. 通过 HomeLayer 选出首页常用入口；
// 3. 用两段连续的滚动叠层承载收藏和全部功能，避免分页器与嵌套滚动抢手势。

enum HomeFeatureDestination
{
    case academic
    case teachingEvaluation
    case leave
    case nanhuRun
    case physicalTest
    case physicalCalculator
    case allCourses
    case chooseCourse
    case bus
    case vehicleReserve
    case chargingStation
    case electricity
    case classroom
    case strategy
    case club
    case gis
    case library
    case libraryCatalog
    case itc
    case aiAssistant
    case debug

    var authorizationScope: FeatureAuthorizationScope?
    {
        switch self
        {
        // 学业总览只读本地记录，查询前由 AcademicView 分别申请考试或成绩授权。
        case .academic: return nil
        case .teachingEvaluation: return .teachingEvaluation
        case .leave: return .leave
        case .nanhuRun: return .nanhuRun
        case .physicalTest: return .physicalTest
        case .allCourses: return .allCourses
        case .chooseCourse: return .chooseCourse
        case .electricity: return .electricity
        case .library: return .libraryReservation
        case .itc: return .itc
        case .aiAssistant: return .aiAssistant
        default: return nil
        }
    }
}

/// 首页顶部的时钟/日期和在华农天数共用同一套液态玻璃卡片规格。
/// 固定高度和内边距后，两张卡片能保持顶边、底边对齐，避免内容变化时跳动。
struct HomeHeaderGlassCard<Content: View>: View
{
    let content: Content
    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    @ScaledMetric(relativeTo: .body) private var minHeight: CGFloat = 72

    /// 两张首页信息卡共用固定高度，内容只负责在卡片内排版。
    static var fixedHeight: CGFloat { 72 }

    init(@ViewBuilder content: () -> Content)
    {
        self.content = content()
    }

    var body: some View
    {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: minHeight, alignment: .center)
            .frame(maxWidth: .infinity)
            .clipShape(shape)
            .optionalLiquidGlass(
                in: shape,
                fallback: Color(uiColor: .secondarySystemBackground).opacity(0.24)
            )
    }
}


struct MenuGridItem: View
{
    let title: String
    let icon: String
    let color: Color
    var isEditing = false
    var onLongPress: (() -> Void)? = nil
    let action: () -> Void
    @Environment(\.colorStyle) private var colorStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var titleMinHeight: CGFloat = 34

    private var resolvedColor: Color { colorStyle.resolve(color) }

    static let iconSize: CGFloat = 60

    var body: some View
    {
        VStack(spacing: 12)
        {
            Button(action: action)
            {
                Image(systemName: icon)
                    .font(.system(size: 26))
                    .foregroundStyle(resolvedColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .nativeGlassButtonStyle(
                shape: .roundedRectangle(radius: 16),
                fillsWidth: true,
                backgroundTint: resolvedColor.opacity(0.18)
            )
            .controlSize(.regular)
            .frame(width: Self.iconSize, height: Self.iconSize)
            .accessibilityLabel(title)
            // 编辑时让系统集合视图接管拖动，图标不再竞争点击手势。
            .allowsHitTesting(!isEditing)

            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: titleMinHeight, alignment: .top)
                .appTextOpacity()
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in onLongPress?() },
            including: isEditing ? .none : .all
        )
    }
}

// MARK: - 入学天数圆环

struct DaysRing: View
{
    let days: Int
    @Environment(\.colorStyle) private var colorStyle
    @ScaledMetric(relativeTo: .body) private var ringSize: CGFloat = 48

    var body: some View
    {
        ZStack
        {
            // 底环
            Circle()
                .stroke(colorStyle.resolve(.green).opacity(0.15), lineWidth: 4)
                .frame(width: ringSize, height: ringSize)

            // 进度环（按一年365天算比例）
            Circle()
                .trim(from: 0, to: min(CGFloat(days) / 365, 1.0))
                .stroke(
                    colorStyle.resolve(.green).opacity(0.6),
                    style: StrokeStyle(lineWidth: 4, lineCap: .round)
                )
                .frame(width: ringSize, height: ringSize)
                .rotationEffect(.degrees(-90))

            // 中间数字 + 文字
            VStack(spacing: 1)
            {
                Text(String(days))
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.primary)
                    .appTextOpacity()

                Text("天")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .appTextOpacity()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("入学第 \(days) 天")
    }
}

#Preview
{
    HomeView()
        .environmentObject(User())
        .environmentObject(IAPStore.preview(hasActiveSubscription: false))
}
