//
//  MainTabView.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/2/9.
//

// MainTabView.swift
import SwiftUI
import UIKit

struct MainTabView: View
{
    @EnvironmentObject var user: User
    @EnvironmentObject var iapStore: IAPStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorStyle) private var colorStyle
    @AppStorage(PreferenceKey.lastShownWhatsNewVersion) private var lastShownWhatsNewVersion = ""
    @AppStorage(PreferenceKey.appDisplayMode) private var displayModeRaw = AppDisplayMode.all.rawValue
    @AppStorage(PreferenceKey.showScheduleTab) private var showScheduleTab = true
    @AppStorage(PreferenceKey.showPersonalSchedule) private var showPersonalSchedule = true
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @State private var whatsNewRelease: WhatsNewRelease?

    private var isScheduleTabVisible: Bool
    {
        showScheduleTab
    }

    init()
    {
        // iOS 26 使用系统 Liquid Glass Tab Bar；旧系统继续使用不透明背景。
        if #available(iOS 26.0, *)
        {
            // 保留系统默认外观，才能显示滚动时的玻璃和边缘模糊。
        }
        else
        {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor.systemBackground

            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    var body: some View
    {
        TabView(selection: $user.account.selectedTab)
        {
            if isScheduleTabVisible
            {
                NavigationStack
                {
                    ScheduleView()
                }
                .tabItem
                {
                    Label(showPersonalSchedule ? "日程与校历" : "校历", systemImage: "calendar.badge.clock")
                }
                .tag(0)
            }

            NavigationStack
            {
                CurriculumView()
            }
            .tabItem
            {
                Label("课表", systemImage: "calendar")
            }
            .tag(1)

            // 首页
            NavigationStack
            {
                HomeView()
            }
            .tabItem
            {
                Label("首页", systemImage: "house.fill")
            }
            .tag(2)

            // 个人中心
            NavigationStack
            {
                ProfileView()
            }
            .tabItem
            {
                Label("我的", systemImage: "person.fill")
            }
            .tag(3)
        }
        .accentColor(colorStyle.resolve(.blue))
        .modifier(MainTabBarBehavior())
        .onChange(of: scenePhase)
        { _, phase in
            guard phase == .active else { return }
            Task
            {
                await iapStore.refreshEntitlements()
            }
        }
        .onAppear
        {
            migrateLegacyFeatureDisplayModeIfNeeded()
            keepSelectionAvailableInCurrentMode()
            showWhatsNewIfNeeded()
            // AC-11：用户同意使用声明后才真正请求 StoreKit 商品与权益。
            Task { await iapStore.bootstrap() }
        }
        .onChange(of: showScheduleTab)
        {
            keepSelectionAvailableInCurrentMode()
        }
        // 无论点「开始使用」还是下滑关闭，都记为已展示。
        .sheet(item: $whatsNewRelease)
        {
            release in
            WhatsNewView(release: release)
            {
                whatsNewRelease = nil
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    /// 升级自旧版“简洁模式 / 无通行证内容”时，补齐新增的独立通行证开关。
    private func migrateLegacyFeatureDisplayModeIfNeeded()
    {
        switch displayModeRaw
        {
        case "simple":
            showCampusPassFeatures = false
            displayModeRaw = AppDisplayMode.noCampusPassContent.rawValue
        case "complete":
            displayModeRaw = AppDisplayMode.all.rawValue
        case AppDisplayMode.noCampusPassContent.rawValue:
            showCampusPassFeatures = false
        default:
            break
        }
    }

    private func showWhatsNewIfNeeded()
    {
        // 只按营销版本精确匹配：没有该版本的新功能内容时不弹（补丁版不再重弹上一版文案）。
        guard let release = WhatsNewCatalog.release(for: AppVersion.version),
              lastShownWhatsNewVersion != release.id else { return }

        // 弹出时立即记录：即使 Sheet 还开着时 App 被划掉，下次启动也不会再弹。
        lastShownWhatsNewVersion = release.id
        whatsNewRelease = release
    }

    private func keepSelectionAvailableInCurrentMode()
    {
        guard !isScheduleTabVisible else { return }

        if user.account.selectedTab == 0
        {
            user.account.selectedTab = 1
        }

        if user.account.defaultTab == 0
        {
            user.account.defaultTab = 1
        }
    }
}

#Preview
{
    MainTabView()
        .environmentObject(User())
        .environmentObject(IAPStore.preview(hasActiveSubscription: false))
}

/// 保持 Tab Bar 始终展开，避免各页面滚动时 Tab Bar 缩到左侧，
/// 也避免叠层手势区域随着系统 Tab Bar 动态改变高度。
private struct MainTabBarBehavior: ViewModifier
{
    func body(content: Content) -> some View
    {
        if #available(iOS 26.0, *)
        {
            content.tabBarMinimizeBehavior(.never)
        }
        else
        {
            content
                .toolbarBackground(.visible, for: .tabBar)
                .toolbarBackground(Color(uiColor: .systemBackground), for: .tabBar)
        }
    }
}
