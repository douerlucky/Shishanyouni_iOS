import SwiftUI

/// 使用静态内容，导出时不绘制勾选框、日历按钮或会过期的倒计时。
struct AcademicExportView: View
{
    let kind: AcademicQueryKind
    let sections: [AcademicSection]
    let scope: AcademicScope
    let totalCourseCount: Int?
    let exportedAt: Date

    var body: some View
    {
        VStack(alignment: .leading, spacing: 20)
        {
            VStack(alignment: .leading, spacing: 6)
            {
                Text(kind == .exam ? "考试安排" : "成绩单")
                    .font(.largeTitle.bold())
                Text(exportCaption)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("导出于 \(exportedAt.formatted(.dateTime.year().month().day().hour().minute()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            if kind == .grade
            {
                let courses = sections.flatMap(\.courseGrades)
                let total = totalCourseCount ?? courses.count
                if total > 0 { GradeSummaryCard(includedGrades: courses, totalCourseCount: total) }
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

    /// 长图必须能自证统计口径：只按学期筛选，不包含列表搜索词。
    private var exportCaption: String
    {
        switch kind
        {
        case .exam:
            return "范围：\(scope.title)"
        case .grade:
            return "统计范围：\(scope.title) · 仅含已勾选校内课程 · 手动成绩不计入 GPA"
        }
    }
}
