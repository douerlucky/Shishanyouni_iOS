#if PALETTE_OFFLINE_TESTS
import Foundation

@main
struct PaletteThemeOfflineTests
{
    static func main()
    {
        precondition(PaletteList.presets.count == 13)
        precondition(Set(PaletteList.presets.map(\.id)).count == 13)
        precondition(
            PaletteList.presets.map(\.id) == [
                "zhiya", "deepseek", "gpt", "claude", "grok", "gemini",
                "kimi", "glm", "minimax", "qwen",
                "morandi", "morandi2", "morandi3",
            ]
        )

        for preset in PaletteList.presets {
            precondition(preset.colors.count == 16 && Set(preset.colors).count == 16)
            precondition(PaletteTheme.colors(from: preset.colors.joined(separator: ",")) == preset.colors)
            for color in preset.colors {
                let value = UInt32(color.dropFirst(), radix: 16)!
                let channels = [Double((value >> 16) & 255), Double((value >> 8) & 255), Double(value & 255)]
                    .map { channel -> Double in
                        let v = channel / 255
                        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
                    }
                let luminance = 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
                precondition(1.05 / (luminance + 0.05) >= 4.5, "\(preset.id): \(color)")
            }
            let value = preset.colors.joined(separator: ",")
            precondition(PaletteTheme.colorHex(for: 0, in: value) == preset.colors[1])
            precondition(PaletteTheme.colorHex(for: 15, in: value) == preset.colors[1])
        }

        print("13 套配色、白字对比度、15 色循环与预设 ID 测试通过")
    }
}
#endif
