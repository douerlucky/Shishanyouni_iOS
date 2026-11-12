import Foundation

struct PalettePreset: Identifiable
{
    let id: String
    let name: String
    /// AI-Chibi 头像的资源名；莫兰迪等没有头像的预设为 nil。
    let avatar: String?
    /// 课程卡片使用的深色，保证白字对比度不低于 4.5。
    let colors: [String]
    /// 色板预览使用的头像主色与背景色，可以比卡片色更亮。
    let displayColors: [String]

    init(
        id: String,
        name: String,
        avatar: String? = nil,
        colors: [String],
        displayColors: [String]? = nil
    )
    {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.colors = colors
        self.displayColors = displayColors ?? colors
    }
}

enum PaletteList
{
    /// 前 10 套 AI-Chibi 主题：卡片色从头像主色族压暗得到，色板预览保留头像的亮色；
    /// 莫兰迪 1/2/3 放在最后。每套 16 色都按“相邻色差最大化”排序。
    static let presets: [PalettePreset] = [
        PalettePreset(id: "zhiya", name: "知芽蓝", avatar: "AIChibiZhiya", colors: [
            "#4A6CC4", "#22335E", "#4B67B5", "#2E3B61", "#586D9E", "#162A72",
            "#4B5981", "#804900", "#3D517F", "#A16008", "#314A94", "#582F00",
            "#304EA3", "#4C3F3A", "#63739D", "#162D80",
        ], displayColors: [
            "#4A6CC4", "#FAE9E3", "#6E93EF", "#FBEAE4", "#7F90BB", "#07125A",
            "#B2A39D", "#1A3286", "#AC6A1B", "#B6C8F6", "#4768C0", "#E8A15A",
            "#4F6BB9", "#DFE8FE", "#2A428C", "#FFD7B3",
        ]),
        PalettePreset(id: "deepseek", name: "DeepSeek 蓝", avatar: "AIChibiDeepSeek", colors: [
            "#536CBA", "#655354", "#394F99", "#262B66", "#6172A7", "#404988",
            "#463637", "#434C8B", "#7F6C6D", "#2C396A", "#5B66A7", "#243E7C",
            "#5E69AA", "#282D69", "#48588B", "#1E2F77",
        ], displayColors: [
            "#536CBA", "#FEE8E9", "#7A96E7", "#24377F", "#7090D5", "#FBE5E6",
            "#6475AA", "#15154F", "#606BAD", "#CEDAFE", "#3B4381", "#99ACE5",
            "#3E5A9B", "#B39FA0", "#526BB8", "#9DBCFE",
        ]),
        PalettePreset(id: "gpt", name: "GPT 紫", avatar: "AIChibiGPT", colors: [
            "#8559B3", "#704060", "#491A71", "#8F5C7D", "#3D2C7A", "#9E4781", "#57575F", "#54277D", "#7366BA", "#502242", "#5A4B9D", "#3A3A41", "#683B93", "#5C0245", "#717179", "#7E2A64"
        ], displayColors: [
            "#C5B2EB", "#7367A2", "#E8B8D0", "#9A6AC8", "#D1C4FA", "#7A5A9A", "#BD9FDB", "#FDF6F9", "#9B81BC", "#E5D5FF", "#8675B0", "#EDE7FF", "#A293D1", "#F8F2FF", "#B199A3", "#5A3A7A"
        ]),
        PalettePreset(id: "claude", name: "Claude 橙", avatar: "AIChibiClaude", colors: [
            "#B34F25", "#2A4314", "#A35039", "#4D3829", "#8A645A", "#641C00",
            "#6C5646", "#4C2B23", "#923100", "#466132", "#83331D", "#314B1D",
            "#866F5E", "#601200", "#5F7C4B", "#6C483F",
        ], displayColors: [
            "#B34F25", "#FFEADB", "#8B655B", "#FFB99F", "#5E7A4A", "#E87F56",
            "#2D4718", "#AB481C", "#87A573", "#9D4B34", "#F9DFCC", "#641500",
            "#CB755C", "#613E35", "#B89F8D", "#34150D",
        ]),
        PalettePreset(id: "grok", name: "Grok 金", avatar: "AIChibiGrok", colors: [
            "#9E6202", "#64575A", "#553100", "#8F5F40", "#5F3B00", "#995B58",
            "#503000", "#7A3E3D", "#906936", "#582121", "#7C4C00", "#46393C",
            "#724D17", "#502504", "#7E7074", "#714325",
        ], displayColors: [
            "#FFC576", "#8A7A6A", "#FFF0D8", "#6A4A10", "#D89A3A", "#794900", "#D38F00", "#8A3A3A", "#E79C27", "#885800", "#EDB24A", "#966700", "#FFDFB1", "#B98500", "#2A2020", "#B07000"
        ]),
        PalettePreset(id: "gemini", name: "Gemini 粉", avatar: "AIChibiGemini", colors: [
            "#6662A5", "#3F3679", "#6C68BB", "#4B4586", "#8C5991", "#332779", "#6D3C73", "#6964BC", "#3C3747", "#534E9E", "#302764", "#5A5565", "#4E1E53", "#4E479B", "#746E80", "#382E7B"
        ], displayColors: [
            "#938AE4", "#CCCBFF", "#6C67BD", "#D59EDB", "#E8E9FF", "#A8A7FF", "#F3F4FF", "#AFB7FF", "#5C5799", "#B9BCFE", "#727DD3", "#D7DBFF", "#5459AB", "#FAD2FF", "#9EA0FA", "#E8E4FF"
        ]),
        PalettePreset(id: "kimi", name: "Kimi 月之亮面", avatar: "AIChibiKimi", colors: [
            "#697587", "#2E2F4F", "#726F82", "#39304A", "#757073", "#383546", "#726986", "#3E393C", "#66688C", "#333E4E", "#505C6D", "#453C5C", "#5B565A", "#4A4C6E", "#555364", "#564D69"
        ], displayColors: [
            "#C3D0DB", "#6A6A7A", "#B3BFCC", "#65747F", "#EEF6FF", "#A89AB8", "#FBF5F9", "#A4AFBE", "#3A3A55", "#92A0AE", "#E3ECF6", "#85909F", "#D6DFEA", "#8A8A9A", "#D8D0E0", "#74828F"
        ]),
        PalettePreset(id: "glm", name: "GLM 灰", avatar: "AIChibiGLM", colors: [
            "#2F3546", "#382F3D", "#77727F", "#3C3443", "#766E7E", "#423739", "#7A6E70", "#3F3B47", "#686E81", "#4F3C42", "#716778", "#554C5B", "#5D5865", "#4C5264", "#605556", "#595261"
        ], displayColors: [
            "#605556", "#D0D8EE", "#605C68", "#FCEEF0", "#766C7D", "#1A1320",
            "#6E7588", "#F8EAEC", "#342C3A", "#95909E", "#3C3544", "#B4A7A9",
            "#574F5F", "#A4ABC0", "#595060", "#C1BBCA",
        ]),
        PalettePreset(id: "minimax", name: "MiniMax 红", avatar: "AIChibiMiniMax", colors: [
            "#AF5649", "#443027", "#873D47", "#631E00", "#A35760", "#6E1B11",
            "#A64D45", "#641E2B", "#923C30", "#80695F", "#893B16", "#620B0C",
            "#634D44", "#7D1108", "#A95835", "#852F2A",
        ], displayColors: [
            "#D96A5A", "#FFE1D5", "#C06C4A", "#F4A0A8", "#AF554D", "#B89E94",
            "#FEE3D8", "#ED8E7E", "#FEEAE1", "#DE7F75", "#741F1C", "#FDA480",
            "#B05749", "#FEDFE1", "#B76972", "#FECAC1",
        ]),
        PalettePreset(id: "qwen", name: "Qwen 蓝", avatar: "AIChibiQwen", colors: [
            "#6464A2", "#654C42", "#6868B1", "#462F26", "#4C4B92", "#51352D",
            "#8B6C63", "#494783", "#82685E", "#3D3A71", "#70534A", "#2E2962",
            "#635161", "#312C70", "#7D6B7B", "#453443",
        ], displayColors: [
            "#6464A2", "#D7B5AB", "#594757", "#8C8EDB", "#2A255D", "#BA9E92",
            "#5958A0", "#B8A4B6", "#585794", "#B9BCFE", "#9E7E75", "#FBDDD1",
            "#8D7A8B", "#FFE0D7", "#8080C1", "#FEEAE1",
        ]),
        PalettePreset(id: "morandi", name: "莫兰迪 1", colors: [
            "#975F6B", "#6B1D26", "#8B5148", "#7E381B", "#946547", "#622D00",
            "#7C5D29", "#664C00", "#7A733D", "#3D4200", "#586B37", "#305D1E",
            "#517E5A", "#5B2358", "#835070", "#7A3454",
        ]),
        PalettePreset(id: "morandi2", name: "莫兰迪 2", colors: [
            "#4B769B", "#123B75", "#516191", "#484687", "#746999", "#4C2A6A",
            "#765481", "#6F386B", "#90607E", "#661E41", "#8A4F5C", "#7F3439",
            "#996157", "#004A5C", "#216D84", "#005780",
        ]),
        PalettePreset(id: "morandi3", name: "莫兰迪 3", colors: [
            "#3C806E", "#004E46", "#147174", "#005E6F", "#397B91", "#00446D",
            "#3A678E", "#284F88", "#606F9E", "#533800", "#6C652A", "#505500",
            "#677A48", "#1A4901", "#3F704B", "#00613D",
        ]),
    ]
}
