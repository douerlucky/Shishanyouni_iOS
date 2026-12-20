import SwiftUI

/// 使用静态内容，导出时不绘制勾选框、日历按钮或会过期的倒计时。
struct AcademicExportView: View
{
    let kind: AcademicQueryKind
    let sections: [AcademicSection]

    var body: some View
    {
        VStack(alignment: .leading, spacing: 20)
        {
            Text(kind == .exam ? "考试安排" : "成绩单")
                .font(.largeTitle.bold())
                .padding(.horizontal, 16)
            if kind == .grade
            {
                let courses = sections.flatMap(\.courseGrades)
                if !courses.isEmpty { GradeSummaryCard(includedGrades: courses) }
            }

            ForEach(sections)
            { section in
                VStack(alignment: .leading, spacing: 14)
                {
                    Text(section.id.title).font(.title2.bold())
                    AcademicSummaryCards(section: section, kind: kind)
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 20)
        .frame(width: 420)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}
