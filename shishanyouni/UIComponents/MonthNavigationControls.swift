import SwiftUI

/// 日程和校历共用原生月份操作，不分别绘制箭头底色与玻璃。
struct MonthNavigationControls: View
{
    @Environment(\.colorStyle) private var colorStyle
    var tint: Color = appActionBlue
    let onPrevious: () -> Void
    let onToday: () -> Void
    let onNext: () -> Void

    private var resolvedTint: Color { colorStyle.resolve(tint) }

    var body: some View
    {
        HStack
        {
            NextButton(systemImage: "chevron.left", tint: resolvedTint, size: 36, action: onPrevious)
                .accessibilityLabel("上个月")
            Spacer()
            Button(action: onToday)
            {
                Text("今天").foregroundStyle(.primary).appTextOpacity()
            }
                .nativeGlassButtonStyle()
                .tint(resolvedTint)
            Spacer()
            NextButton(systemImage: "chevron.right", tint: resolvedTint, size: 36, action: onNext)
                .accessibilityLabel("下个月")
        }
    }
}
