import SwiftUI

/// 汇总、单科、考试与导出共用同一个卡片样式，深色模式使用系统分组底色。
extension View
{
    func academicCard(padding: CGFloat = 16) -> some View
    {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
            }
    }
}

/// 全部学期和全学年按学期折叠，单学期直接显示内容。
struct AcademicSections<Content: View>: View
{
    let sections: [AcademicSection]
    let kind: AcademicQueryKind
    let grouped: Bool
    var focusedID: UUID?
    var expandAll = false
    @ViewBuilder var content: (AcademicSection) -> Content

    @State private var expansion: [AcademicPeriod: Bool] = [:]

    private var initialPeriod: AcademicPeriod?
    {
        if let focusedID, let section = sections.first(where: { $0.records.contains { $0.id == focusedID } }) {
            return section.id
        }
        return sections.first?.id
    }

    var body: some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            ForEach(sections)
            { section in
                if grouped
                {
                    DisclosureGroup(isExpanded: expanded(section))
                    {
                        content(section)
                    } label: {
                        HStack
                        {
                            Text(section.id.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(kind == .exam
                                 ? "\(section.records.reduce(0) { $0 + $1.exams.count }) 场"
                                 : "\(section.records.count) 项")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disclosureGroupStyle(SemesterCardStyle())
                }
                else
                {
                    content(section)
                }
            }
        }
        .padding(.horizontal, 16)
        .onChange(of: focusedID) {
            if focusedID != nil, let initialPeriod { expansion[initialPeriod] = true }
        }
    }

    private func expanded(_ section: AcademicSection) -> Binding<Bool>
    {
        Binding(
            get: { expansion[section.id] ?? (expandAll || section.id == initialPeriod) },
            set: { expansion[section.id] = $0 }
        )
    }
}

/// 收起时只有胶囊形标题栏，展开后给内层卡片留出 10 点间距。
private struct SemesterCardStyle: DisclosureGroupStyle
{
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View
    {
        VStack(spacing: 0)
        {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 10)
                {
                    configuration.label
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 20)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "已展开" : "已收起")

            if configuration.isExpanded
            {
                configuration.content.padding([.horizontal, .bottom], 10)
            }
        }
        .background {
            if configuration.isExpanded {
                RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color(uiColor: .quaternarySystemFill))
            } else {
                Capsule().fill(Color(uiColor: .quaternarySystemFill))
            }
        }
    }
}

/// 导入结果和导出长图展示相同的只读卡片。
struct AcademicSummaryCards: View
{
    let section: AcademicSection
    let kind: AcademicQueryKind

    var body: some View
    {
        VStack(spacing: 12) {
            switch kind {
            case .exam:
                ForEach(section.examRows()) { row in
                    ExamSummaryCard(exam: row.exam)
                }
            case .grade:
                ForEach(section.manualGrades) { record in
                    if let grade = record.grade { ManualGradeCard(record: record, grade: grade) }
                }
                if let school = section.schoolGrades {
                    GradeGrid(records: school.records) { _, grade in
                        GradeCard(grade: grade)
                    }
                }
            }
        }
    }
}
