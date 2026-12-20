import SwiftUI

/// 课表和所有课程共用顶部学期菜单。浏览只更新所在页面，切换当前学期须进入设置。
struct CurriculumSemesterMenu: View
{
    @EnvironmentObject private var store: CurriculumStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let semester: CurriculumSemester
    let select: (CurriculumSemester) -> Void
    var showSettings: (() -> Void)? = nil
    var title: String? = nil

    private var isCompact: Bool { verticalSizeClass == .compact }

    var body: some View
    {
        Menu
        {
            Section(title == nil ? "浏览学期" : "查看学期")
            {
                Picker("学期", selection: Binding(get: { semester }, set: select))
                {
                    ForEach(store.availableSemesters) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.inline)
            }

            if semester != store.currentSemester || showSettings != nil
            {
                Section("当前学期：\(store.currentSemester.shortTitle)")
                {
                    if semester != store.currentSemester
                    {
                        Button("回到当前学期", systemImage: "arrow.uturn.backward") {
                            select(store.currentSemester)
                        }
                    }
                    if let showSettings
                    {
                        Button("切换当前学期…", systemImage: "calendar.badge.clock", action: showSettings)
                    }
                }
            }
        }
        label:
        {
            HStack(spacing: 5)
            {
                if let title, !isCompact
                {
                    VStack(spacing: 0)
                    {
                        Text(title).font(.system(size: 15, weight: .semibold))
                        Text(semester.shortTitle).font(.system(size: 12, weight: .medium))
                    }
                }
                else
                {
                    Text(semester.shortTitle).font(.system(size: 17, weight: .bold))
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .appTextOpacity()
            .padding(.horizontal, 14)
            // 让材质本身覆盖导航栏控件的高度，避免按钮样式再叠一层内边距。
            .frame(height: isCompact ? 32 : 44)
            .selectorCapsule()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(title == nil ? "浏览学期或切换当前学期" : "所有课程，查看学期")
        .accessibilityValue(semester.title)
    }
}
