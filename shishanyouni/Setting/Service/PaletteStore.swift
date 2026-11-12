import Foundation

/// 保存主题并通知课表 Widget 更新，不修改已有课程及其手动颜色。
enum PaletteStore
{
    static let imageSourceKey = "themePaletteImageSource"

    /// 旧版预设 ID 到新 AI 主题的对应关系，避免升级后停在已经不存在的选项上。
    private static let legacyIDMap: [String: String] = [
        "ocean": "deepseek",
        "forest": "qwen",
        "sunset": "claude",
        "lavender": "gpt",
        "teal": "gemini",
        "rose": "minimax",
        "amber": "grok",
    ]

    /// 预设的配色由 App 版本决定；升级后即使本地还存着旧一版预设，也同步成新配色。
    /// 图片配色和默认配色没有预设 ID，不会被覆盖。
    static func migrateLegacyPresetIfNeeded()
    {
        let defaults = UserDefaults.standard
        let id = defaults.string(forKey: PaletteTheme.selectionKey) ?? ""
        let resolvedID = PaletteList.presets.contains(where: { $0.id == id })
            ? id : legacyIDMap[id]
        guard let preset = PaletteList.presets.first(where: { $0.id == resolvedID }) else { return }
        let canonical = preset.colors.joined(separator: ",")
        guard defaults.string(forKey: PaletteTheme.storageKey) != canonical
                || defaults.string(forKey: PaletteTheme.selectionKey) != preset.id else { return }
        save(preset.colors, selectionID: preset.id)
    }

    static func save(_ colors: [String], selectionID: String, imageSource: String = "")
    {
        let value = colors.joined(separator: ",")
        UserDefaults.standard.set(value, forKey: PaletteTheme.storageKey)
        UserDefaults.standard.set(selectionID, forKey: PaletteTheme.selectionKey)
        UserDefaults.standard.set(imageSource, forKey: imageSourceKey)
        WidgetAppGroup.defaults?.set(value, forKey: PaletteTheme.storageKey)
        WidgetAppGroup.defaults?.set(selectionID, forKey: PaletteTheme.selectionKey)
        CurriculumWidgetSync.reloadWidget()
    }
}
