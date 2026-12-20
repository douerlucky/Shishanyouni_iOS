import Foundation

enum PreferenceDefaults
{
    static let liquidGlassEnabled = true
    static let textOpacity = 1.0
    static let componentOpacity = 1.0

    /// 只为缺省项提供默认值，不覆盖用户保存的关闭状态。
    static func register(in defaults: UserDefaults = .standard)
    {
        defaults.register(defaults: [
            PreferenceKey.prefShowClock: true,
            PreferenceKey.prefShowEnrollmentDays: true,
            PreferenceKey.prefShowNextEvent: true,
            PreferenceKey.appDisplayMode: AppDisplayMode.all.rawValue,
            PreferenceKey.showScheduleTab: true,
            PreferenceKey.showPersonalSchedule: true,
            PreferenceKey.showCampusPassFeatures: true,
            PreferenceKey.showCampusPassCard: true,
            PreferenceKey.enableLiquidGlassEffect: liquidGlassEnabled,
            PreferenceKey.componentOpacity: componentOpacity,
            PreferenceKey.textOpacity: textOpacity,
            PreferenceKey.backgroundImageOpacity: PaletteTheme.defaultBackgroundOpacity,
            PreferenceKey.profileBackgroundEnabled: false,
        ])
    }
}
