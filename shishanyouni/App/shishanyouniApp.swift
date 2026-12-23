//
//  shishanyouniApp.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/2/4.
//

import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct shishanyouniApp: App
{
    @StateObject private var user = User()
    // AC-11：同意使用声明前不创建自动请求 StoreKit 的实例，由 MainTabView.onAppear 调 bootstrap()。
    @StateObject private var iapStore = IAPStore(autoload: false)
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(PreferenceKey.acceptedAppDisclaimerRevision) private var acceptedDisclaimerRevision = ""
    @AppStorage(PaletteTheme.storageKey) private var paletteColors = ""
    @AppStorage(PaletteTheme.selectionKey) private var paletteSelection = ""
    @AppStorage(PaletteStore.imageSourceKey) private var paletteImageSource = ""
    @AppStorage(PreferenceKey.scheduleBackgroundImageFilename) private var backgroundFilename = ""

    private var colorStyle: ColorStyle
    {
        // 预设颜色直接按 ID 取当前版本，避免本地还存着旧配色时继续显示旧色。
        let id = PaletteTheme.selectedID(paletteSelection, value: paletteColors)
        if let preset = PaletteList.presets.first(where: { $0.id == id })
        {
            return ColorStyle(palette: preset.colors.joined(separator: ","))
        }

        return ColorStyle(palette: PaletteTheme.effectiveValue(
            paletteColors, selectionID: paletteSelection, hasCampusPass: iapStore.hasActiveSubscription
        ))
    }

    init()
    {
        PreferenceDefaults.register()

        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
        else
        {
            return
        }

        PaletteStore.migrateLegacyPresetIfNeeded()

        #if DEBUG
        // UI 测试按真实首次启动流程验证同意/拒绝，不影响发布版本。
        if ProcessInfo.processInfo.arguments.contains("--reset-app-disclaimer")
        {
            UserDefaults.standard.removeObject(forKey: PreferenceKey.acceptedAppDisclaimerRevision)
        }
        #endif
        ElectricityBGTaskManager.shared.register()
    }

    private func requestNotificationPermission()
    {
        UNUserNotificationCenter.current().delegate = CurriculumNotificationManager.shared
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        { granted, _ in
            print(granted ? "✅ 通知权限已授权" : "⚠️ 通知权限被拒绝")
        }
    }

    var body: some Scene
    {
        WindowGroup
        {
            Group
            {
                if acceptedDisclaimerRevision == AppUsageDisclaimer.revision
                {
                    MainTabView()
                        .onAppear
                        {
                            // 先完成声明确认，再请求系统权限，避免首次启动弹窗互相抢占。
                            requestNotificationPermission()
                            user.curriculum.updateStudyPeriod(user.account.studyPeriod)
                            user.curriculum.bootstrap()
                            PersonalScheduleWidgetSync.sync()
                            NextCourseSync.syncCurrent()
                        }
                }
                else
                {
                    AppDisclaimerWelcomeView
                    {
                        acceptedDisclaimerRevision = AppUsageDisclaimer.revision
                    }
                }
            }
            .environmentObject(user)
            .environmentObject(iapStore)
            .environmentObject(user.curriculum)
            .environment(\.colorStyle, colorStyle)
            .tint(colorStyle.accentColor)
            .networkRetryBanner()
            .task(id: "\(backgroundFilename)|\(paletteImageSource)|\(paletteSelection)|\(iapStore.hasActiveSubscription)") {
                await refreshImagePaletteIfNeeded()
            }
            .onChange(of: user.account.studyPeriod)
            { _, period in
                guard acceptedDisclaimerRevision == AppUsageDisclaimer.revision else { return }
                user.curriculum.updateStudyPeriod(period)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))
            { _ in
                guard acceptedDisclaimerRevision == AppUsageDisclaimer.revision else { return }
                user.refreshStudyPeriodIfNeeded()
            }
            .onChange(of: scenePhase)
            { _, newPhase in
                guard newPhase == .active,
                      acceptedDisclaimerRevision == AppUsageDisclaimer.revision else { return }
                PersonalScheduleWidgetSync.sync()
                user.refreshStudyPeriodIfNeeded()
                NextCourseSync.syncCurrent()
                // CS-4：回前台补排上课提醒。
                user.curriculum.refreshCurrentTimetableDependents()
            }
        }
    }

    /// 已选择图片主题后，更换背景时继续跟随；未选择图片主题时不改变用户配色。
    @MainActor
    private func refreshImagePaletteIfNeeded() async
    {
        guard PaletteTheme.selectedID(paletteSelection, value: paletteColors) == PaletteTheme.imageID else { return }
        // 旧版可能用独立图片生成配色但没有设置背景；不在启动时清除用户已有选择。
        guard !backgroundFilename.isEmpty else { return }
        guard iapStore.hasActiveSubscription, paletteImageSource != backgroundFilename else { return }
        let filename = backgroundFilename
        let data = await Task.detached(priority: .userInitiated) {
            BackgroundImageStore.loadData(named: filename)
        }.value
        guard !Task.isCancelled, let data,
              let extracted = try? await ImagePaletteExtractor.extract(from: data), !Task.isCancelled else { return }

        let defaults = UserDefaults.standard
        let currentID = PaletteTheme.selectedID(
            defaults.string(forKey: PaletteTheme.selectionKey) ?? "",
            value: defaults.string(forKey: PaletteTheme.storageKey) ?? ""
        )
        guard currentID == PaletteTheme.imageID,
              defaults.string(forKey: PreferenceKey.scheduleBackgroundImageFilename) == filename,
              iapStore.hasActiveSubscription else { return }
        PaletteStore.save(extracted.card, selectionID: PaletteTheme.imageID, imageSource: filename)
    }
}