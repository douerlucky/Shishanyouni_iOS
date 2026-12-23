// “我的”页面；设置页面位于 Setting。

import SwiftUI

struct ProfileView: View
{
    @EnvironmentObject var user: User
    @EnvironmentObject var iapStore: IAPStore
    @Environment(\.colorStyle) private var colorStyle
    @State private var navigateToSubscription = false
    @State private var whatsNewRelease: WhatsNewRelease?
    @State private var backgroundImage: UIImage?
    @State private var backgroundLoadTask: Task<Void, Never>?
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @AppStorage(PreferenceKey.showCampusPassCard) private var showCampusPassCard = true
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundImageFilename = ""
    @AppStorage(PreferenceKey.backgroundImageOpacity) private var backgroundOpacity: Double = PaletteTheme.defaultBackgroundOpacity
    @AppStorage(PreferenceKey.profileBackgroundEnabled) private var profileBackgroundEnabled = false
    @AppStorage(PreferenceKey.showScheduleTab) private var showScheduleTab = true

    private var hidesCampusPassContent: Bool
    {
        !showCampusPassFeatures
    }

    /// “我的”列表行的白色底板也接入组件不透明度。
    private var profileRowBackground: some View
    {
        Color(uiColor: .secondarySystemGroupedBackground)
            .componentBackgroundOpacity()
    }

    private var greeting: String
    {
        switch Calendar.current.component(.hour, from: Date()) {
        case 0..<2: return "凌晨好，还在卷吗"
        case 2..<5: return "这么晚了，还不睡吗"
        case 5..<9: return "早上好"
        case 9..<11: return "上午好"
        case 11..<13: return "中午好"
        case 13..<14: return "中午好，午睡了吗"
        case 14..<17: return "下午好"
        case 17..<19: return "下午好，吃饭了吗"
        case 19..<21: return "晚上好"
        default: return "晚上好，今天辛苦了"
        }
    }

    private var greetingText: String
    {
        let name = user.account.nickname.isEmpty ? user.account.school_id : user.account.nickname
        return name.isEmpty ? greeting : "\(greeting)，\(name)"
    }

    var body: some View
    {
        List
        {
            Text(greetingText)
                .font(.title3.weight(.semibold))
                .foregroundColor(.primary)
                .appTextOpacity()
                .listRowBackground(Color.clear)

            Section
            {
                NavigationLink
                {
                    AccountView()
                } label: {
                    AccountCard()
                }
            }
            .listRowBackground(profileRowBackground)

            if !hidesCampusPassContent && showCampusPassCard
            {
            Section
            {
                let cardShape = RoundedRectangle(cornerRadius: 22, style: .continuous)
                let iconShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                let campusPassTint = colorStyle.resolve(Color(red: 23 / 255, green: 144 / 255, blue: 204 / 255))

                Button
                {
                    navigateToSubscription = true
                } label: {
                    VStack(alignment: .leading, spacing: 14)
                    {
                        HStack(spacing: 14)
                        {
                            ZStack
                            {
                                iconShape
                                    .fill(campusPassTint.opacity(0.14))
                                    .componentBackgroundOpacity()
                                    .frame(width: 52, height: 52)

                                Image(systemName: iapStore.hasActiveSubscription ? "checkmark.shield.fill" : "crown.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundColor(campusPassTint)
                            }

                            VStack(alignment: .leading, spacing: 8)
                            {
                                Text("校园通行证")
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .foregroundColor(.primary)
                                    .appTextOpacity()

                                Text(
                                    iapStore.hasActiveSubscription
                                    ? "狮山有你iOS校园通行证用户，可使用狮山有你iOS全部功能"
                                    : "订阅狮山有你iOS校园通行证，畅享所有功能"
                                )
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                                .appTextOpacity()
                            }

                            Spacer(minLength: 0)
                        }

                        Text(iapStore.hasActiveSubscription ? "已开通" : "立即开通")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(iapStore.hasActiveSubscription ? Color.green : campusPassTint)
                            .appTextOpacity()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background
                            {
                                Capsule()
                                    .fill((iapStore.hasActiveSubscription ? Color.green : campusPassTint).opacity(0.12))
                                    .componentBackgroundOpacity()
                            }
                    }
                    // 原来的白边 inset 已经在下面通过 listRowInsets 清零；
                    // 这里把蓝色底的 padding 补齐到原白边的宽度，让蓝色铺满整行。
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background
                    {
                        cardShape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .overlay(cardShape.fill(campusPassTint.opacity(0.12)))
                            .componentBackgroundOpacity()
                    }
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            }

            Section(header: Text("新功能").appTextOpacity())
            {
                Button
                {
                    whatsNewRelease = WhatsNewCatalog.releaseForDisplay(version: AppVersion.version)
                } label: {
                    HStack(spacing: 15)
                    {
                        Image(systemName: "sparkles")
                            .foregroundColor(.white)
                            .frame(width: 30, height: 30)
                            .background { colorStyle.resolve(.orange).componentBackgroundOpacity() }
                            .cornerRadius(6)

                        VStack(alignment: .leading, spacing: 2)
                        {
                            Text("查看新功能")
                                .foregroundColor(.primary)
                                .appTextOpacity()
                            Text("看看这次更新了什么")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .appTextOpacity()
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundColor(Color(.systemGray3))
                    }
                }
                .buttonStyle(.plain)
            }
            .listRowBackground(profileRowBackground)

            // 第二组：设置入口；具体内容分别放入独立子页面。
            Section(header: Text("设置").appTextOpacity())
            {
                NavigationLink
                {
                    AppModeSettingView()
                } label: {
                    ProfileSettingRow(
                        title: "功能显示设置",
                        icon: "rectangle.3.group.fill",
                        color: .indigo
                    )
                }

                NavigationLink
                {
                    CurriculumDisplayScaleSettingView()
                } label: {
                    ProfileSettingRow(
                        title: "调整课表显示比例",
                        icon: "textformat.size",
                        color: .purple
                    )
                }

                NavigationLink
                {
                    BackgroundPaletteView()
                } label: {
                    ProfileSettingRow(
                        title: "背景与主题配色",
                        icon: "paintpalette.fill",
                        color: .pink
                    )
                }

                Picker(selection: $user.account.defaultTab)
                {
                    if showScheduleTab { Text("课表与校历").tag(0) }
                    Text("课表").tag(1)
                    Text("首页").tag(2)
                    Text("我的").tag(3)
                } label: {
                    ProfileSettingRow(title: "默认启动页面", icon: "house.fill", color: .orange)
                }

                if !hidesCampusPassContent
                {
                    NavigationLink
                    {
                        WidgetSettingView()
                    } label: {
                        ProfileSettingRow(
                            title: "小组件",
                            icon: "widget.large.badge.plus",
                            color: .orange
                        )
                    }
                }

                NavigationLink
                {
                    PrivacyAuthorizationView()
                } label: {
                    ProfileSettingRow(
                        title: "隐私与授权",
                        icon: "hand.raised.fill",
                        color: .teal
                    )
                }

                NavigationLink
                {
                    AboutUs()
                } label: {
                    ProfileSettingRow(
                        title: "关于狮山有你iOS",
                        icon: "info.circle.fill",
                        color: .blue
                    )
                }
            }
            .listRowBackground(profileRowBackground)

            // 暂停展示「试试知途」。
            // Section
            // {
            //     AdView()
            //         .listRowInsets(EdgeInsets())
            //         .listRowBackground(Color.clear)
            // }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
        .background {
            PageBackgroundView(image: backgroundImage, isEnabled: profileBackgroundEnabled, opacity: backgroundOpacity)
        }
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(isPresented: $navigateToSubscription)
        {
            SubscriptionView()
        }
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
        .onAppear
        {
            loadProfileBackgroundImage()
        }
        .onChange(of: backgroundImageFilename)
        {
            loadProfileBackgroundImage()
        }
        .onChange(of: profileBackgroundEnabled)
        { _, _ in
            loadProfileBackgroundImage()
        }
        .onDisappear
        {
            backgroundLoadTask?.cancel()
        }
    }

    private func loadProfileBackgroundImage()
    {
        backgroundLoadTask?.cancel()
        guard profileBackgroundEnabled, !backgroundImageFilename.isEmpty else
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
            guard !Task.isCancelled, filename == backgroundImageFilename, profileBackgroundEnabled else { return }
            backgroundImage = image
        }
    }
}

/// “我的”页所有设置入口共用的图标样式。
///
