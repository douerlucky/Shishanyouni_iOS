import SwiftUI
import UIKit

struct HomeView: View
{
    /// 每个入口各自对应一个导航开关；功能卡片的 action 只负责把相应开关设为 true。
    /// 这些状态集中在 HomeView，避免 Grid 组件和具体业务页面互相依赖。
    @State private var navigateToAcademic = false
    @State private var navigateDebugRoom = false
    @State private var navigateToTeachingEvaluation = false
    @State private var navigateToLeave = false
    @State private var navigateToNanhuRun = false
    @State private var navigateToPhysicalTest = false
    @State private var navigateToPhysicalTestCalculator = false
    @State private var navigateToAllCoueseSearch = false
    @State private var navigateToChooseCourse = false
    @State private var navigateToBus = false
    @State private var showVehicleReserveSheet = false
    @State private var navigateToChargingStation = false
    @State private var navigateElectricity = false
    @State private var navigateToClassroom = false
    @State private var navigateToStrategy = false
    @State private var navigateToClub = false
    @State private var navigateToGIS = false
    @State private var navigateToLibrary = false
    @State private var navigateToLibraryCatalog = false
    @State private var navigateToITC = false
    @State private var navigateToAIAssistant = false
    @State private var isEditingFavorites = false
    @State private var isCatalogOpen = false
    @State private var pendingFeature: HomeFeatureDestination?
    @State private var pendingAuthorizationScope: FeatureAuthorizationScope?
    @State private var showSubscriptionSheet = false
    @State private var authorizationApproved = false
    @State private var backgroundImage: UIImage?
    @State private var backgroundLoadTask: Task<Void, Never>?
    // 只保存引用，由两个局部视图订阅，避免上拉时每帧重建首页内容。
    @State private var stackAppearance = HomeStackAppearance()
    /// 常用入口的选择/排序状态。必须由 @StateObject 持有，避免首页重绘时丢失编辑状态。
    @StateObject private var homeLayer = HomeLayer()

    @EnvironmentObject var iapStore: IAPStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var enrollmentCardWidth: CGFloat = 88
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundImageFilename = ""
    @AppStorage(PreferenceKey.backgroundImageOpacity) private var backgroundOpacity: Double = PaletteTheme.defaultBackgroundOpacity
    @AppStorage(PreferenceKey.homeBackgroundEnabled) private var homeBackgroundEnabled: Bool = false
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true

    private var hidesCampusPassContent: Bool
    {
        !showCampusPassFeatures
    }

    @EnvironmentObject var user: User

    private var isGuestMode: Bool
    {
        user.account.school_id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var featuredFeatures: [HomeFeatureItem]
    {
        // 用 key 先恢复 HomeLayer 保存的顺序，再从全量功能中取回完整显示/跳转信息。
        let candidateMap = Dictionary(uniqueKeysWithValues: allFeatures.map { ($0.key, $0) })
        let orderedKeys = homeLayer.visiblePreferredKeys(from: allFeatures.map(\.key))

        return orderedKeys.compactMap { candidateMap[$0] }
    }

    private var allFeatures: [HomeFeatureItem]
    {
        // 首页功能的唯一入口清单：新增一个功能通常要在此定义 item，
        // 再在下方 navigationDestination 中补上目标页面。
        var items: [HomeFeatureItem] = []

        if !isGuestMode
        {
            items.append(HomeFeatureItem(key: .academic, title: "学业", icon: "graduationcap.fill", color: AdaptiveColors.red1) {
                openFeature(.academic)
            })
            items.append(HomeFeatureItem(key: .teachingEvaluation, title: "学生评教", icon: "text.bubble.fill", color: AdaptiveColors.blue1) {
                openFeature(.teachingEvaluation)
            })
            items.append(HomeFeatureItem(key: .leave, title: "请假申请", icon: "envelope.badge.fill", color: AdaptiveColors.orange2) {
                openFeature(.leave)
            })
            items.append(HomeFeatureItem(key: .allCourses, title: "全校课程查询", icon: "mail.and.text.magnifyingglass", color: AdaptiveColors.yellow1) {
                openFeature(.allCourses)
            })
            if !hidesCampusPassContent
            {
                items.append(HomeFeatureItem(key: .chooseCourse, title: "选课(beta)", icon: "checklist", color: AdaptiveColors.yellow2) {
                    openFeature(.chooseCourse)
                })
            }
        }

        items.append(HomeFeatureItem(key: .classroom, title: "空教室查询", icon: "door.left.hand.open", color: AdaptiveColors.green1) {
            openFeature(.classroom)
        })
        // 馆藏接口不需要校园账号，因此游客也可以使用此入口。
        items.append(HomeFeatureItem(key: .libraryCatalog, title: "馆藏检索", icon: "books.vertical.fill", color: AdaptiveColors.purple2) {
            openFeature(.libraryCatalog)
        })

        if !isGuestMode
        {
            items.append(HomeFeatureItem(key: .nanhuRun, title: "环湖跑查询", icon: "figure.run", color: AdaptiveColors.cyan1) {
                openFeature(.nanhuRun)
            })
            if !hidesCampusPassContent
            {
                items.append(HomeFeatureItem(key: .physicalTest, title: "体测查询", icon: "figure.run.square.stack.fill", color: AdaptiveColors.blue1) {
                    openFeature(.physicalTest)
                })
            }
        }

        items.append(HomeFeatureItem(key: .physicalCalculator, title: "体测计算器", icon: "plus.forwardslash.minus", color: AdaptiveColors.blue2) {
            openFeature(.physicalCalculator)
        })

        if !isGuestMode
        {
            if !hidesCampusPassContent
            {
                items.append(HomeFeatureItem(key: .itc, title: "ITC作业平台\n(beta)", icon: "chevron.left.forwardslash.chevron.right", color: AdaptiveColors.green2) {
                    openFeature(.itc)
                })
                items.append(HomeFeatureItem(key: .library, title: "图书馆预约（beta）", icon: "building.columns.fill", color: AdaptiveColors.cyan2) {
                    openFeature(.library)
                })
            }
            items.append(HomeFeatureItem(key: .electricity, title: "宿舍电费", icon: "gauge.with.needle.fill", color: AdaptiveColors.purple1) {
                openFeature(.electricity)
            })
        }

        items.append(HomeFeatureItem(key: .bus, title: "校车查询", icon: "bus", color: AdaptiveColors.red2) {
            openFeature(.bus)
        })
        items.append(HomeFeatureItem(key: .vehicleReserve, title: "入校车辆预约", icon: "car.fill", color: AdaptiveColors.blue2) {
            openFeature(.vehicleReserve)
        })
        items.append(HomeFeatureItem(key: .chargingStation, title: "充电桩在哪儿", icon: "bolt.fill", color: AdaptiveColors.green2) {
            openFeature(.chargingStation)
        })
        items.append(HomeFeatureItem(key: .strategy, title: "攻略", icon: "info.bubble", color: AdaptiveColors.orange2) {
            openFeature(.strategy)
        })
        items.append(HomeFeatureItem(key: .club, title: "社团", icon: "person.2.fill", color: AdaptiveColors.yellow2) {
            openFeature(.club)
        })
        // 智学助手入口按产品要求继续隐藏（AI 代码与授权/隐私能力保留，入口暂不开放）。
        // items.append(HomeFeatureItem(key: .aiAssistant, title: "智学助手\n(beta)", icon: "sparkles", color: AdaptiveColors.purple2) {
        //     openFeature(.aiAssistant)
        // })

        #if DEBUG
        //items.append(HomeFeatureItem(key: .debug, title: "Debug", icon: "ladybug.fill", color: AdaptiveColors.purple2) {
        //    navigateDebugRoom = true
        //})
        #endif

        return items
    }

    private func loadHomeBackgroundImage()
    {
        backgroundLoadTask?.cancel()
        guard homeBackgroundEnabled, !backgroundImageFilename.isEmpty else
        {
            backgroundImage = nil
            return
        }
        let filename = backgroundImageFilename
        backgroundLoadTask = Task
        {
            let image = await BackgroundImageStore.loadImageAsync(
                named: filename,
                maxPixelSize: BackgroundImageStore.screenPixelSize
            )
            guard !Task.isCancelled, filename == backgroundImageFilename, homeBackgroundEnabled else { return }
            backgroundImage = image
        }
    }

    private func enterFavoriteEditing()
    {
        guard !isEditingFavorites else { return }
        isEditingFavorites = true
    }

    private func exitFavoriteEditing()
    {
        guard isEditingFavorites else { return }
        isEditingFavorites = false
    }

    private func selectFeature(_ feature: HomeFeatureItem)
    {
        guard !isEditingFavorites else { return }
        feature.action()
    }

    private func openFeature(_ destination: HomeFeatureDestination)
    {
        guard let scope = destination.authorizationScope
        else
        {
            navigate(to: destination)
            return
        }

        pendingFeature = destination

        if scope.requiresCampusPass, !iapStore.hasActiveSubscription
        {
            showSubscriptionSheet = true
            return
        }

        presentAuthorizationIfNeeded(for: destination)
    }

    private func presentAuthorizationIfNeeded(for destination: HomeFeatureDestination)
    {
        guard let scope = destination.authorizationScope
        else
        {
            pendingFeature = nil
            navigate(to: destination)
            return
        }

        if FeatureAuthorizationStore.isAuthorized(scope, account: user.account.school_id)
        {
            pendingFeature = nil
            navigate(to: destination)
        }
        else
        {
            // 先把 sheet 内容准备好，再触发展示，避免 sheet 打开时短暂出现空白页。
            pendingAuthorizationScope = scope
        }
    }

    private func handleSubscriptionDismissal()
    {
        guard let destination = pendingFeature,
              let scope = destination.authorizationScope,
              scope.requiresCampusPass
        else { return }

        if iapStore.hasActiveSubscription
        {
            presentAuthorizationIfNeeded(for: destination)
        }
        else
        {
            pendingFeature = nil
        }
    }

    private func handleAuthorizationDismissal()
    {
        guard authorizationApproved, let destination = pendingFeature
        else
        {
            authorizationApproved = false
            pendingFeature = nil
            return
        }

        authorizationApproved = false
        pendingFeature = nil
        DispatchQueue.main.async
        {
            navigate(to: destination)
        }
    }

    private func navigate(to destination: HomeFeatureDestination)
    {
        switch destination
        {
        case .academic: navigateToAcademic = true
        case .teachingEvaluation: navigateToTeachingEvaluation = true
        case .leave: navigateToLeave = true
        case .nanhuRun: navigateToNanhuRun = true
        case .physicalTest: navigateToPhysicalTest = true
        case .physicalCalculator: navigateToPhysicalTestCalculator = true
        case .allCourses: navigateToAllCoueseSearch = true
        case .chooseCourse: navigateToChooseCourse = true
        case .bus: navigateToBus = true
        case .vehicleReserve: showVehicleReserveSheet = true
        case .chargingStation: navigateToChargingStation = true
        case .electricity: navigateElectricity = true
        case .classroom: navigateToClassroom = true
        case .strategy: navigateToStrategy = true
        case .club: navigateToClub = true
        case .gis: navigateToGIS = true
        case .library: navigateToLibrary = true
        case .libraryCatalog: navigateToLibraryCatalog = true
        case .itc: navigateToITC = true
        case .aiAssistant: navigateToAIAssistant = true
        case .debug: navigateDebugRoom = true
        }
    }

    var body: some View
    {
        homeOverviewPage
        .background
        {
            HomeStackBlurredContent(appearance: stackAppearance)
            {
                PageBackgroundView(
                    image: backgroundImage,
                    isEnabled: homeBackgroundEnabled,
                    opacity: backgroundOpacity
                )
            }
            // 模糊和壁纸一起覆盖顶部、Tab 栏后方，不改变前景的安全区布局。
            .ignoresSafeArea()
        }
        .navigationTitle("首页")
        .navigationBarTitleDisplayMode(.large)
        .onAppear
        {
            loadHomeBackgroundImage()
            // 覆盖“启动时已自动登录”的场景；已有自定义首页时该调用不会改动顺序。
            homeLayer.applyFirstLoginDefaultsIfNeeded(for: user.account.school_id)
        }
        .onChange(of: backgroundImageFilename)
        {
            loadHomeBackgroundImage()
        }
        .onChange(of: homeBackgroundEnabled)
        { _, _ in
            loadHomeBackgroundImage()
        }
        .onDisappear
        {
            backgroundLoadTask?.cancel()
        }
        .onChange(of: user.account.school_id)
        { _, username in
            // LoginView 登录成功后会更新 username，此处立即切换首次登录的默认入口。
            homeLayer.applyFirstLoginDefaultsIfNeeded(for: username)
        }
        .sheet(isPresented: $showVehicleReserveSheet)
        { VehicleReserveSheet() }
        .sheet(isPresented: $showSubscriptionSheet, onDismiss: handleSubscriptionDismissal)
        {
            NavigationStack
            {
                SubscriptionView()
            }
        }
        .sheet(item: $pendingAuthorizationScope, onDismiss: handleAuthorizationDismissal)
        { scope in
            FeatureAuthorizationSheet(scope: scope)
            { remember in
                if remember
            {
                    FeatureAuthorizationStore.rememberAuthorization(
                        scope,
                        account: user.account.school_id
                    )
                }
                authorizationApproved = true
            }
        }
        .toolbar
        {
            ToolbarItem(placement: .topBarTrailing)
            {
                Button
                {
                    if isEditingFavorites
                    {
                        exitFavoriteEditing()
                    }
                    else
                    {
                        enterFavoriteEditing()
                    }
                } label: {
                    Image(systemName: isEditingFavorites ? "checkmark.circle.fill" : "square.and.pencil")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel(isEditingFavorites ? "完成编辑" : "编辑功能入口")
            }
        }
        // allFeatures 中的 action 只切换状态，真正的页面路由集中在这里，便于查找和维护。
        .navigationDestination(isPresented: $navigateToAcademic)
        { AcademicView().id(user.account.school_id) }
        .navigationDestination(isPresented: $navigateDebugRoom) { DebugRoom() }
        .navigationDestination(isPresented: $navigateToTeachingEvaluation)
        { TeachingEvaluationView() }
        .navigationDestination(isPresented: $navigateToLeave)
        { LeaveView() }
        .navigationDestination(isPresented: $navigateToNanhuRun)
        { NanhuRunView() }
        .navigationDestination(isPresented: $navigateToPhysicalTest)
        { PhysicalTestView() }
        .navigationDestination(isPresented: $navigateToPhysicalTestCalculator) { PhysicalTestCalculatorView() }
        .navigationDestination(isPresented: $navigateToAllCoueseSearch)
        { AllCourseView() }
        .navigationDestination(isPresented: $navigateToChooseCourse)
        { ChooseCourseView() }
        .navigationDestination(isPresented: $navigateToBus)
        { SchoolBusView() }
        .navigationDestination(isPresented: $navigateToChargingStation)
        { WheresElectronicView() }
        .navigationDestination(isPresented: $navigateElectricity)
        { ElectricityView() }
        .navigationDestination(isPresented: $navigateToClassroom)
        { ClassroomView() }
        .navigationDestination(isPresented: $navigateToStrategy)
        { AllStrategy() }
        .navigationDestination(isPresented: $navigateToClub)
        { AllClub() }
        .navigationDestination(isPresented: $navigateToGIS)
        { SchoolGISView() }
        .navigationDestination(isPresented: $navigateToLibrary)
        { LibraryOverviewView() }
        .navigationDestination(isPresented: $navigateToLibraryCatalog)
        { LibraryCatalogSearchView() }
        .navigationDestination(isPresented: $navigateToITC)
        { ITCView() }
        .navigationDestination(isPresented: $navigateToAIAssistant)
        { AIAssistantView().id(user.account.school_id) }
    }

    private var homeOverviewPage: some View
    {
        HomeStackContainer(appearance: stackAppearance, isCatalogOpen: $isCatalogOpen)
        {
                // 第一层：收藏内容默认完整占据当前屏幕，第二层不会提前露出。
                VStack(alignment: .leading, spacing: 0)
                {
                    VStack(alignment: .leading, spacing: 8)
                    {
                        HStack(alignment: .top, spacing: 12)
                        {
                            if user.account.showClock
                            {
                                HomeClockCard()
                                    .frame(maxWidth: .infinity)
                            }

                            if !user.account.showClock
                            {
                                Spacer()
                            }

                            // 入学天数圆环
                            if let days = user.account.daysSinceEnrollment, user.account.showEnrollmentDays
                            {
                                HomeHeaderGlassCard
                                {
                                    DaysRing(days: days)
                                }
                                .frame(width: min(enrollmentCardWidth, 132))
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 10)

                        // 游客模式提示（当没有学号时显示）
                        if user.account.school_id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        {
                            VStack(alignment: .leading, spacing: 8)
                            {
                                Text("当前为游客模式")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.secondary)

                                Text("欢迎使用狮山有你！\n来一起探索校园生活吧！")
                                    .font(.system(.title2, design: .rounded, weight: .bold))
                                    .foregroundColor(.primary)

                                Text("游客模式下可使用公开信息与本地工具功能，登录后可解锁个性化校园服务。")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .appTextOpacity()
                        }
                    }

                    // 接下来3天事件横向滑动卡片
                    if !isGuestMode, user.account.showNextEvent
                    {
                        VStack(alignment: .leading)
                        {
                            Text("下一个安排")
                                .font(.system(.title2, design: .rounded, weight: .heavy))
                                .padding(16)
                                .appTextOpacity()

                            NextEventView()
                                .padding(.vertical, 4)
                        }
                    }

                    // 首页的常用功能入口 Grid：由 HomeLayer 的偏好决定内容和顺序。
                    VStack(alignment: .leading, spacing: 14)
                    {
                        HStack(alignment: .firstTextBaseline)
                        {
                            Text("常用功能")
                                .font(.system(.title2, design: .rounded, weight: .heavy))
                                .appTextOpacity()

                            Spacer()

                            // AC-4：VoiceOver 与普通用户都能从按钮（而不是只能靠上拉手势）打开全部功能。
                            Button
                            {
                                isCatalogOpen = true
                            } label: {
                                Label("全部功能", systemImage: "square.grid.2x2")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .accessibilityHint("展开全部功能目录，可添加常用入口")
                            .accessibilityIdentifier("homeAllFunctionsButton")
                        }
                        .padding(.horizontal, 16)

                        if featuredFeatures.isEmpty
                        {
                            Button
                            {
                                isCatalogOpen = true
                            } label: {
                                Label("从全部功能添加常用入口", systemImage: "plus.circle")
                                    .font(.subheadline)
                            }
                            .padding(.horizontal, 16)
                            .accessibilityHint("展开全部功能目录")
                            .accessibilityIdentifier("homeEmptyFavoritesAddButton")
                        }

                        HomeFeatureGridView(
                            features: featuredFeatures,
                            isEditing: isEditingFavorites,
                            onSelect: selectFeature,
                            onAccessory: { feature in
                                homeLayer.remove(feature.key)
                            },
                            onStartEditing: {
                                enterFavoriteEditing()
                            },
                            onReorder: { orderedKeys in
                                homeLayer.updateVisibleOrder(orderedKeys)
                            }
                        )
                        .frame(height: HomeFeatureGridView.height(for: featuredFeatures.count, dynamicTypeSize: dynamicTypeSize))
                        .padding(.horizontal, 16)
                    }
                    .padding(.top, 20)

                }
            }
            allFunctionsContent:
            {
                AllFunctionView(
                    features: allFeatures,
                    homeLayer: homeLayer,
                    isEditing: $isEditingFavorites,
                    onSelect: selectFeature,
                    onClose: { isCatalogOpen = false }
                )
            }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

}

/// 首页时钟独立成子 View：TimelineView 每秒只刷新自己，不再驱动整个首页 body 重算（AC-8）。
private struct HomeClockCard: View
{
    var body: some View
    {
        TimelineView(.periodic(from: .now, by: 1))
        { context in
            HomeHeaderGlassCard
            {
                VStack(alignment: .leading, spacing: 2)
                {
                    Text(Weekday.dateTitle(for: context.date))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                        .appTextOpacity()

                    Text(Self.timeFormatter.string(from: context.date))
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .appTextOpacity()
                }
            }
        }
    }

    /// 只创建一次，不再每秒 new DateFormatter。
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss" // 显示 几点:几分:几秒
        return formatter
    }()
}