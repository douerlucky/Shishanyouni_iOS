import SwiftUI

/// 所有主要蓝色操作共用系统蓝，保持课表和查询页面一致。
let appActionBlue = Color.blue

/// 默认主题不覆盖各处原有颜色；自定义主题使用颜色数组的第一项作为强调色。
struct ColorStyle: Equatable
{
    let palette: String

    static let `default` = ColorStyle(palette: "")

    var accentColor: Color?
    {
        PaletteTheme.colors(from: palette).first.flatMap(Color.init(hex:))
    }

    func resolve(_ original: Color) -> Color
    {
        accentColor ?? original
    }

    func courseColor(for index: Int) -> Color?
    {
        PaletteTheme.colorHex(for: index, in: palette).flatMap(Color.init(hex:))
    }
}

private struct ColorStyleKey: EnvironmentKey
{
    static let defaultValue = ColorStyle.default
}

extension EnvironmentValues
{
    var colorStyle: ColorStyle
    {
        get { self[ColorStyleKey.self] }
        set { self[ColorStyleKey.self] = newValue }
    }
}
