import PaletteKit
import UIKit

/// 将图片中的颜色整理成适合课表白色文字的配色。
@available(iOS 17.0, *)
enum ImagePaletteExtractor
{
    enum ExtractionError: Error { case noColors }

    struct ExtractedPalette
    {
        /// 色板预览用：保留图片本身的亮色。
        let display: [String]
        /// 课程卡片用：压暗到白字可读。
        let card: [String]
    }

    static func extract(from data: Data) async throws -> ExtractedPalette
    {
        // 预设色板是 16 色；图片配色也取够 16 色，预览和课程循环才一致。
        let options = ExtractionOptions(
            colorCount: 17,
            quality: .default,
            colorSpace: .oklch,
            ignoreWhite: true,
            fallbackStrategy: .relax
        )
        let palette = try await PaletteExtractor().palette(from: .data(data), options: options)
        try Task.checkCancellation()

        var display = displayColors(from: palette.colors)
        guard let displayFirst = display.first else {
            throw ExtractionError.noColors
        }
        // 单色图片也要为课程留出第二项，首色始终只用作强调色。
        if display.count == 1 { display.append(displayFirst) }
        display = expand(display, to: 16, mode: .display)
        // 第一色是强调色：取图片里最饱和、最像主体的颜色，而不是背景白。
        display = moveAccentFirst(display)

        // 卡片色沿用图片色相，但把明度拉开，避免 hash 到相近的暗色。
        let card = spreadCardColors(display)

        return ExtractedPalette(display: display, card: card)
    }

    /// 提取结果不足 16 色时，从原图颜色派生少量色相/明度变体。
    /// display 模式保留图片亮度；card 模式压暗到白字可读。
    /// 把图片色相保留，但把 15 个课程色的明度均匀铺开。
    /// 单纯统一压暗会让 hash 到的颜色都挤在同一个亮度，卡片就分不清。
    private static func spreadCardColors(_ display: [String]) -> [String]
    {
        guard let accent = display.first else { return [] }
        var result = [cardVariant(of: accent, targetL: 0.42)]
        let rest = Array(display.dropFirst())
        guard !rest.isEmpty else { return result }

        let sorted = rest.sorted { oklchL($0) < oklchL($1) }
        let targets = cardTargets(count: sorted.count)
        for (index, hex) in sorted.enumerated()
        {
            result.append(cardVariant(of: hex, targetL: targets[index]))
        }
        return result
    }

    /// 15 个目标明度：0.30…0.55 均匀取值后深浅交错。
    private static func cardTargets(count: Int) -> [Double]
    {
        guard count > 1 else { return [0.42] }
        let step = 0.25 / Double(count - 1)
        var targets: [Double] = []
        var low = 0
        var high = count - 1
        while low <= high
        {
            targets.append(0.30 + step * Double(low))
            low += 1
            if low <= high
            {
                targets.append(0.30 + step * Double(high))
                high -= 1
            }
        }
        return targets
    }

    private static func oklchL(_ hex: String) -> Double
    {
        guard let value = UInt32(hex.dropFirst(), radix: 16) else { return 0 }
        let rgb = RGB(
            r: UInt8((value >> 16) & 0xFF),
            g: UInt8((value >> 8) & 0xFF),
            b: UInt8(value & 0xFF)
        )
        return OKLCHConversion.rgbToOKLCH(rgb).l
    }

    private static func cardVariant(of hex: String, targetL: Double) -> String
    {
        guard let value = UInt32(hex.dropFirst(), radix: 16) else { return hex }
        let source = OKLCHConversion.rgbToOKLCH(RGB(
            r: UInt8((value >> 16) & 0xFF),
            g: UInt8((value >> 8) & 0xFF),
            b: UInt8(value & 0xFF)
        ))
        var lightness = min(0.55, max(0.22, targetL))
        for _ in 0..<40
        {
            let rgb = OKLCHConversion.oklchToRGB(OKLCH(l: lightness, c: source.c, h: source.h))
            let hex = String(format: "#%02X%02X%02X", rgb.r, rgb.g, rgb.b)
            if whiteContrast(of: hex) >= 4.5 { return hex }
            lightness -= 0.005
        }
        return hex
    }

    private static func whiteContrast(of hex: String) -> Double
    {
        guard let value = UInt32(hex.dropFirst(), radix: 16) else { return 0 }
        let red = CGFloat((value >> 16) & 0xFF) / 255
        let green = CGFloat((value >> 8) & 0xFF) / 255
        let blue = CGFloat(value & 0xFF) / 255
        return 1.05 / (luminance(red: red, green: green, blue: blue) + 0.05)
    }

    /// 图片配色的强调色应该是画面主体（头发/衣服/主体物），
    /// 而不是占比最大的白色背景。
    private static func moveAccentFirst(_ colors: [String]) -> [String]
    {
        guard colors.count > 1, let accent = accentIndex(in: colors) else { return colors }
        var result = colors
        let color = result.remove(at: accent)
        result.insert(color, at: 0)
        return result
    }

    private static func accentIndex(in colors: [String]) -> Int?
    {
        var bestIndex: Int?
        var bestScore: CGFloat = -1
        for (index, hex) in colors.enumerated()
        {
            guard let value = UInt32(hex.dropFirst(), radix: 16) else { continue }
            let color = UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
            var hue: CGFloat = 0
            var saturation: CGFloat = 0
            var brightness: CGFloat = 0
            var alpha: CGFloat = 0
            guard color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
                continue
            }
            // 饱和度优先，同时避免选到过暗的深色。
            let score = saturation * (0.2 + 0.8 * brightness)
            if score > bestScore
            {
                bestScore = score
                bestIndex = index
            }
        }
        return bestIndex
    }

    private enum ExpandMode { case display, card }

    private static func expand(_ colors: [String], to target: Int, mode: ExpandMode) -> [String]
    {
        var result = Array(colors.prefix(target))
        guard !result.isEmpty else { return result }

        let hueOffsets: [CGFloat] = [0.015, -0.015, 0.03, -0.03, 0.045, -0.045, 0.06, -0.06]
        let brightnessScales: [CGFloat] = mode == .card
            ? [0.9, 0.8, 0.7, 0.6, 0.5]
            : [1.18, 0.9, 1.3, 0.8, 1.42]
        var attempt = 0
        while result.count < target, attempt < 500
        {
            let base = colors[attempt % colors.count]
            let hueOffset = hueOffsets[(attempt / colors.count) % hueOffsets.count]
            let brightnessScale = brightnessScales[(attempt / (colors.count * hueOffsets.count)) % brightnessScales.count]
            if let variant = variant(
                of: base,
                hueOffset: hueOffset,
                brightnessScale: brightnessScale,
                darkenToCard: mode == .card
            ), !result.contains(variant) {
                result.append(variant)
            }
            attempt += 1
        }
        return result
    }

    private static func variant(
        of hex: String,
        hueOffset: CGFloat,
        brightnessScale: CGFloat,
        darkenToCard: Bool
    ) -> String?
    {
        guard let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        let source = UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard source.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return nil
        }

        let shiftedHue = (hue + hueOffset).truncatingRemainder(dividingBy: 1)
        let adjustedSaturation = min(1, max(0, saturation * 1.08))
        var adjustedBrightness = min(0.98, max(0.05, brightness * brightnessScale))
        var color = UIColor(
            hue: shiftedHue < 0 ? shiftedHue + 1 : shiftedHue,
            saturation: adjustedSaturation,
            brightness: adjustedBrightness,
            alpha: 1
        )
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }

        if darkenToCard
        {
            while luminance(red: red, green: green, blue: blue) > 0.14
            {
                adjustedBrightness *= 0.9
                color = UIColor(
                    hue: shiftedHue < 0 ? shiftedHue + 1 : shiftedHue,
                    saturation: adjustedSaturation,
                    brightness: adjustedBrightness,
                    alpha: 1
                )
                guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
            }
        }

        return String(
            format: "#%02X%02X%02X",
            Int((red * 255).rounded()),
            Int((green * 255).rounded()),
            Int((blue * 255).rounded())
        )
    }

    /// 预览用的原图颜色：不压暗，只做去重。
    static func displayColors(from palette: [PaletteColor]) -> [String]
    {
        var seen = Set<String>()
        return palette.compactMap { color in
            let red = CGFloat(color.rgb.r) / 255
            let green = CGFloat(color.rgb.g) / 255
            let blue = CGFloat(color.rgb.b) / 255
            let hex = String(
                format: "#%02X%02X%02X",
                Int((red * 255).rounded()),
                Int((green * 255).rounded()),
                Int((blue * 255).rounded())
            )
            return seen.insert(hex).inserted ? hex : nil
        }
    }

    static func colors(from palette: [PaletteColor]) -> [String]
    {
        var seen = Set<String>()
        return palette.compactMap { color in
            let source = UIColor(
                red: CGFloat(color.rgb.r) / 255,
                green: CGFloat(color.rgb.g) / 255,
                blue: CGFloat(color.rgb.b) / 255,
                alpha: 1
            )
            var hue: CGFloat = 0
            var saturation: CGFloat = 0
            var brightness: CGFloat = 0
            var alpha: CGFloat = 0
            guard source.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return nil }

            var adjusted = UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            guard adjusted.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }

            // 原课表及小组件使用白字。对过亮的图片颜色适度压暗，保持白字可读。
            while luminance(red: red, green: green, blue: blue) > 0.15 {
                brightness *= 0.9
                adjusted = UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
                guard adjusted.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
            }
            let hex = String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
            return seen.insert(hex).inserted ? hex : nil
        }
    }

    private static func luminance(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGFloat
    {
        func linear(_ value: CGFloat) -> CGFloat
        {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
