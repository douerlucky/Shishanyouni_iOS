import Foundation
import Testing
@testable import shishanyouni
import PaletteKit

struct PaletteThemeTests
{
    @Test("图片配色过滤无效值，空配色使用默认颜色")
    func validatesStoredPalette()
    {
        #expect(PaletteTheme.colors(from: "#112233,broken,#ABCDEF") == ["#112233", "#ABCDEF"])
        #expect(PaletteTheme.colorHex(for: 0, in: "") == nil)
        #expect(PaletteTheme.colorHex(for: 2, in: "#112233,#ABCDEF") == "#ABCDEF")
        #expect(PaletteTheme.colorHex(for: -1, in: "#112233,#ABCDEF") == "#ABCDEF")
    }

    @Test("强调色不参与课程循环，并处理越界与空配色")
    func courseColorsSkipAccent()
    {
        let value = "#111111,#222222,#333333"
        #expect(PaletteTheme.colorHex(for: 0, in: value) == "#222222")
        #expect(PaletteTheme.colorHex(for: 1, in: value) == "#333333")
        #expect(PaletteTheme.colorHex(for: 2, in: value) == "#222222")
        #expect(PaletteTheme.colorHex(for: -1, in: value) == "#333333")
        #expect(PaletteTheme.colorHex(for: 0, in: "#111111") == nil)
    }

    @Test("图片配色需要通行证，预设配色不需要")
    func imagePaletteRequiresPass()
    {
        let value = "#111111,#222222"
        #expect(PaletteTheme.effectiveValue(value, selectionID: "image", hasCampusPass: false) == "")
        #expect(PaletteTheme.effectiveValue(value, selectionID: "image", hasCampusPass: true) == value)
        #expect(PaletteTheme.effectiveValue(value, selectionID: "morandi", hasCampusPass: false) == value)
        #expect(PaletteTheme.effectiveValue(value, selectionID: "default", hasCampusPass: true) == "")
        #expect(PaletteTheme.selectedID("", value: value) == "image")
    }

    @Test("十三套预设均包含 1 个强调色和 15 个课程颜色")
    func presetsAreValid()
    {
        #expect(PaletteList.presets.count == 13)
        #expect(Set(PaletteList.presets.map(\.id)).count == 13)
        for preset in PaletteList.presets {
            #expect(preset.colors.count == 16)
            #expect(Set(preset.colors).count == 16)
            #expect(preset.displayColors.count == 16)
            #expect(Set(preset.displayColors).count == 16)
            #expect(PaletteTheme.colors(from: preset.colors.joined(separator: ",")) == preset.colors)
            #expect(PaletteTheme.colors(from: preset.displayColors.joined(separator: ",")) == preset.displayColors)
        }
    }

    @Test("预设 ID 固定，升级时按 ID 同步配色")
    func presetIDsAreStable()
    {
        #expect(
            PaletteList.presets.map(\.id) == [
                "zhiya", "deepseek", "gpt", "claude", "grok", "gemini",
                "kimi", "glm", "minimax", "qwen",
                "morandi", "morandi2", "morandi3",
            ]
        )
    }

    @Test("所有预设颜色都保证白字对比度不低于 4.5")
    func presetsKeepWhiteTextReadable()
    {
        for preset in PaletteList.presets {
            for color in preset.colors {
                #expect(
                    1.05 / (relativeLuminance(of: color) + 0.05) >= 4.5,
                    "\(preset.id) \(color)"
                )
            }
        }
    }

    @Test("所有预设相邻色块的 OKLab 距离足够大")
    func presetsAreDistinct()
    {
        for preset in PaletteList.presets {
            var minimum = Double.infinity
            for index in preset.colors.indices {
                let next = (index + 1) % preset.colors.count
                minimum = min(minimum, deltaE(preset.colors[index], preset.colors[next]))
            }
            #expect(minimum >= 0.055, "\(preset.id) 相邻色最小 OKLab 距离 \(minimum)")
        }
    }

    @Test("色板预览色也有足够的相邻区分度")
    func displayColorsAreDistinct()
    {
        for preset in PaletteList.presets {
            var minimum = Double.infinity
            for index in preset.displayColors.indices {
                let next = (index + 1) % preset.displayColors.count
                minimum = min(minimum, deltaE(preset.displayColors[index], preset.displayColors[next]))
            }
            #expect(minimum >= 0.055, "\(preset.id) 预览色相邻最小 OKLab 距离 \(minimum)")
        }
    }

    @Test("三套莫兰迪的全局最小色差仍然足够大")
    func morandiPresetsAreDistinct()
    {
        for id in ["morandi", "morandi2", "morandi3"] {
            guard let preset = PaletteList.presets.first(where: { $0.id == id }) else {
                Issue.record("缺少预设 \(id)")
                continue
            }

            var minimum = Double.infinity
            for lhs in preset.colors.indices {
                for rhs in preset.colors.indices where rhs > lhs {
                    minimum = min(minimum, deltaE(preset.colors[lhs], preset.colors[rhs]))
                }
            }
            #expect(minimum >= 0.05, "\(id) 最小 OKLab 距离 \(minimum)")
        }
    }

    @Test("AI 主题都有头像，莫兰迪保持无头像")
    func aiPresetsHaveAvatars()
    {
        for preset in PaletteList.presets {
            if preset.id.hasPrefix("morandi") {
                #expect(preset.avatar == nil)
            } else {
                #expect(preset.avatar != nil, "\(preset.id) 缺少头像")
            }
        }
    }

    @Test("图片配色压暗后仍保持白字对比度")
    @available(iOS 17.0, *)
    func imagePaletteKeepsContrast()
    {
        let palette = [
            PaletteColor(r: 255, g: 220, b: 120),
            PaletteColor(r: 250, g: 120, b: 150),
            PaletteColor(r: 40, g: 180, b: 230),
            PaletteColor(r: 30, g: 30, b: 30),
        ]
        let colors = ImagePaletteExtractor.colors(from: palette)
        #expect(colors.count == 4)
        for color in colors {
            #expect(1.05 / (relativeLuminance(of: color) + 0.05) >= 4.5, "\(color)")
        }
    }

    @Test("图片配色不会用过亮的白色背景遮住白字")
    @available(iOS 17.0, *)
    func adjustsBrightColors()
    {
        let colors = ImagePaletteExtractor.colors(from: [.white, .white])
        #expect(colors.count == 1)
        #expect(colors.first != "#FFFFFF")
        #expect(PaletteTheme.colors(from: colors.joined(separator: ",")) == colors)
    }

    // MARK: - 颜色校验

    private func rgbComponents(_ hex: String) -> (Double, Double, Double)?
    {
        guard hex.count == 7, hex.first == "#", let value = UInt32(hex.dropFirst(), radix: 16) else {
            return nil
        }
        return (
            Double((value >> 16) & 0xFF),
            Double((value >> 8) & 0xFF),
            Double(value & 0xFF)
        )
    }

    private func relativeLuminance(of hex: String) -> Double
    {
        guard let (red, green, blue) = rgbComponents(hex) else { return 0 }
        let channels = [red, green, blue].map { channel -> Double in
            let value = channel / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }

    private func deltaE(_ lhs: String, _ rhs: String) -> Double
    {
        guard let left = rgbComponents(lhs), let right = rgbComponents(rhs) else { return 0 }
        let leftRGB = RGB(r: UInt8(left.0), g: UInt8(left.1), b: UInt8(left.2))
        let rightRGB = RGB(r: UInt8(right.0), g: UInt8(right.1), b: UInt8(right.2))
        let leftOKLCH = OKLCHConversion.rgbToOKLCH(leftRGB)
        let rightOKLCH = OKLCHConversion.rgbToOKLCH(rightRGB)

        let leftA = leftOKLCH.c * cos(leftOKLCH.h * .pi / 180)
        let leftB = leftOKLCH.c * sin(leftOKLCH.h * .pi / 180)
        let rightA = rightOKLCH.c * cos(rightOKLCH.h * .pi / 180)
        let rightB = rightOKLCH.c * sin(rightOKLCH.h * .pi / 180)

        return sqrt(
            pow(leftOKLCH.l - rightOKLCH.l, 2)
                + pow(leftA - rightA, 2)
                + pow(leftB - rightB, 2)
        )
    }
}
