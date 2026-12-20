import SwiftUI

struct ImportResultsSheet: View
{
    @Environment(\.dismiss) private var dismiss
    let changes: Academic
    let kind: AcademicQueryKind?
    let componentSummary: String?
    @State private var page: AcademicQueryKind

    init(changes: Academic, kind: AcademicQueryKind?, componentSummary: String?)
    {
        self.changes = changes
        self.kind = kind
        self.componentSummary = componentSummary
        let gradesOnly = changes.exams.isEmpty && (!changes.courseGrades.isEmpty || componentSummary != nil)
        _page = State(initialValue: kind ?? (gradesOnly ? .grade : .exam))
    }

    var body: some View
    {
        let sections = changes.sections(for: page)
        NavigationStack
        {
            VStack(spacing: 14)
            {
                Picker("本次导入", selection: $page) {
                    Text("考试 \(changes.exams.count)").tag(AcademicQueryKind.exam)
                    Text("成绩 \(changes.courseGrades.count)").tag(AcademicQueryKind.grade)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                if let componentSummary {
                    Text(componentSummary).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                }
                if sections.isEmpty {
                    let skipped = kind != nil && kind != page
                    ContentUnavailableView(
                        skipped ? "本次未选择\(page.title)" : "没有新增或更新的\(page.title)",
                        systemImage: skipped ? "minus.circle" : "checkmark.circle",
                        description: Text("已保留原有记录。")
                    )
                } else {
                    ScrollView {
                        AcademicSections(sections: sections, kind: page, grouped: true) { section in
                            AcademicSummaryCards(section: section, kind: page)
                        }
                        .id(page)
                        .padding(.bottom)
                    }
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("本次新增与更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}
