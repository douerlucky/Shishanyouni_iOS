import SwiftUI

/// 课表和所有课程共用顶部学期菜单。浏览只更新所在页面，切换当前学期须进入设置。
struct CurriculumSemesterMenu: View
{
    @EnvironmentObject private var store: CurriculumStore
    let semester: CurriculumSemester
    let select: (CurriculumSemester) -> Void

    var body: some View
    {
        Menu(semester.shortTitle)
        {
            Picker("查看学期", selection: Binding(get: { semester }, set: select))
            {
                ForEach(store.availableSemesters) { item in
                    Text(item == store.currentSemester ? "\(item.title)（本学期）" : item.title)
                        .tag(item)
                }
            }
            .pickerStyle(.inline)
        }
        .menuIndicator(.visible)
        .accessibilityLabel("查看学期")
        .accessibilityValue(semester.title)
    }
}
