import SwiftUI

/// 账号绑定、查询等页面共用的服务来源选项。
protocol QuerySourceOption: CaseIterable, Hashable, Identifiable
{
    var title: String { get }
}

/// 已在页面内展示的双来源使用系统分段选择器，避免再叠加一层选择 Sheet。
struct DataSourceTabs<Source: QuerySourceOption>: View
{
    @Binding var selection: Source

    var body: some View
    {
        Picker("数据源", selection: $selection)
        {
            ForEach(Array(Source.allCases)) { source in Text(source.title).tag(source) }
        }
        .pickerStyle(.segmented)
    }
}

extension View
{
    /// 独立选择器使用原色玻璃。已在玻璃底栏内时，复用底栏材质，只加系统填充。
    func selectorCapsule() -> some View
    {
        foregroundStyle(.primary)
            .contentShape(Capsule())
            .optionalLiquidGlass(in: Capsule(), fallback: Color(uiColor: .tertiarySystemFill), interactive: true)
    }
}

private struct QuerySelectorLabel: View
{
    let title: String
    var fontSize: CGFloat = 14

    var body: some View
    {
        Text(title)
            .font(.system(size: fontSize, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .allowsTightening(true)
            .appTextOpacity()
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: QueryControlMetrics.height)
            .selectorCapsule()
    }
}

struct DataSourceSelector<Source: QuerySourceOption>: View
{
    @Binding var selection: Source
    var fontSize: CGFloat = 14
    var selectionTitle = "选择数据源"

    var body: some View
    {
        Menu
        {
            Picker(selectionTitle, selection: $selection)
            {
                ForEach(Array(Source.allCases)) { source in Text(source.title).tag(source) }
            }
            .pickerStyle(.inline)
        } label: {
            QuerySelectorLabel(title: selection.title, fontSize: fontSize)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(selectionTitle)
        .accessibilityValue(selection.title)
    }
}

/// 年份和学期共用紧凑宽度，具体选择内容由页面提供。
struct SemesterSelector: View
{
    let title: String
    let action: () -> Void
    var width: CGFloat = 112

    var body: some View
    {
        Button(action: action) { QuerySelectorLabel(title: title) }
            .buttonStyle(.plain)
            .frame(width: width)
    }
}

struct TeachingBuildingSelector: View
{
    let title: String
    let action: () -> Void

    var body: some View
    {
        Button(action: action) { QuerySelectorLabel(title: title) }
            .buttonStyle(.plain)
    }
}
