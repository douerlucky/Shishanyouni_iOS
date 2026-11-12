import SwiftUI

struct BackgroundPaletteView: View
{
    private enum Page: String, CaseIterable, Identifiable
    {
        case background = "背景"
        case palette = "主题配色"
        var id: String { rawValue }
    }

    @State private var page: Page = .background

    var body: some View
    {
        VStack(spacing: 0) {
            Picker("设置类型", selection: $page) {
                ForEach(Page.allCases) { page in
                    Text(page.rawValue).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            switch page {
            case .background: BackgroundSettingView()
            case .palette: PaletteView()
            }
        }
        .navigationTitle("背景与主题配色")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
