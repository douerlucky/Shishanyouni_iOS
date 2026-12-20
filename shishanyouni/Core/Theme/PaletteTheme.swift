import Foundation

/// App 与 Widget 共用的主题配色约定：首色是强调色，其余颜色用于课程。
enum PaletteTheme
{
    /// 沿用旧图片配色存储键，避免升级后丢失此前选择。
    static let storageKey = "curriculumImageColorPalette"
    static let selectionKey = "selectedThemePalette"
    static let defaultBackgroundOpacity = 0.2
    static let defaultID = "default"
    static let imageID = "image"

    static func colors(from value: String) -> [String]
    {
        value.split(separator: ",").compactMap { part in
            let hex = String(part)
            guard hex.count == 7, hex.first == "#", UInt32(hex.dropFirst(), radix: 16) != nil else { return nil }
            return hex
        }
    }

    static func colorHex(for index: Int, in value: String) -> String?
    {
        let palette = Array(colors(from: value).dropFirst())
        guard !palette.isEmpty else { return nil }
        let offset = index % palette.count
        return palette[offset >= 0 ? offset : offset + palette.count]
    }

    /// 旧版只有图片配色，没有选项 ID；按图片配色迁移并继续检查通行证。
    static func selectedID(_ storedID: String, value: String) -> String
    {
        guard storedID.isEmpty else { return storedID }
        return colors(from: value).isEmpty ? defaultID : imageID
    }

    static func effectiveValue(_ value: String, selectionID: String, hasCampusPass: Bool) -> String
    {
        let id = selectedID(selectionID, value: value)
        guard id != defaultID, id != imageID || hasCampusPass,
              colors(from: value).count >= 2 else { return "" }
        return colors(from: value).joined(separator: ",")
    }

}
