import SwiftUI

struct GradeResults<Actions: View>: View
{
    @EnvironmentObject private var user: User
    @EnvironmentObject private var iapStore: IAPStore
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true

    let sections: [AcademicSection]
    let grouped: Bool
    @Binding var actionError: String?
    let focusedID: UUID?
    let searching: Bool
    @ViewBuilder var actions: (AcademicRecord) -> Actions

    var body: some View
    {
        let grades = sections.flatMap(\.courseGrades)
        let pinned = sections.flatMap(\.records).filter { $0.grade?.isPinned == true }
        VStack(alignment: .leading, spacing: 12)
        {
            if !searching, !pinned.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("已置顶", systemImage: "pin.fill").font(.headline)
                    gradeCards(pinned, pinnedCopy: true)
                }
                .padding(.horizontal, 16)
            }
            if !searching, !grades.isEmpty {
                Text(sections.count == 1 ? "总成绩 · \(sections[0].id.title)" : "总成绩")
                    .font(.title2.bold())
                    .padding(.horizontal, 16)
                GradeSummaryCard(includedGrades: grades.filter(\.countsTowardGPA),
                                 totalCourseCount: grades.count)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("单科成绩").font(.title2.bold())
                if showCampusPassFeatures, !grades.isEmpty {
                    Text("长按成绩卡片显示成绩组成")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            AcademicSections(sections: sections, kind: .grade, grouped: grouped,
                             focusedID: focusedID, expandAll: searching) { section in
                gradeCards(section.records)
            }
        }
    }

    // 置顶区和学期内复用同一批记录。只有学期内的卡片用作跳转目标。
    private func gradeCards(_ records: [AcademicRecord], pinnedCopy: Bool = false) -> some View
    {
        let manual = records.filter { $0.kind == .other }
        let school = records.filter { $0.kind == .course }
        return VStack(spacing: 9) {
            ForEach(manual) { record in
                if let grade = record.grade {
                    ManualGradeCard(record: record, grade: grade)
                        .contextMenu { actions(record) }
                        .gradeFocus(grade, focusedID: focusedID, pinnedCopy: pinnedCopy)
                }
            }
            if !school.isEmpty {
                GradeGrid(records: school) { record, grade in
                    schoolCard(record, grade)
                        .gradeFocus(grade, focusedID: focusedID, pinnedCopy: pinnedCopy)
                }
            }
        }
    }

    private func schoolCard(_ record: AcademicRecord, _ grade: Grade) -> some View
    {
        // 在页面取出权限值。系统单独托管预览时，不依赖页面的 EnvironmentObject。
        let enabled = showCampusPassFeatures
        let locked = !iapStore.hasActiveSubscription
        return GradeCard(grade: grade) {
            do {
                try user.setGradeIncludedInGPA(!grade.countsTowardGPA, recordID: record.id,
                                               username: user.account.school_id)
            } catch { actionError = error.localizedDescription }
        }
        .contextMenu {
            actions(record)
        } preview: {
            Group {
                if enabled { GradeContextPreview(grade: grade, locked: locked) }
                else { GradeCard(grade: grade) }
            }
            .frame(width: enabled ? 320 : 260)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ManualGradeCard: View
{
    let record: AcademicRecord
    let grade: Grade

    var body: some View
    {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if grade.isPinned == true {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(.tint)
                            .accessibilityLabel("已置顶")
                    }
                    Text(record.name).font(.headline)
                }
                if let exam = record.exams.first {
                    Text("\(exam.examDate)  \(exam.examTime)")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text(record.period.title).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(grade.cj).font(.system(.title2, design: .rounded, weight: .bold))
                if let fullScore = grade.fullScore {
                    Text("/\(fullScore)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .layoutPriority(1)
        }
        .academicCard(padding: 12)
        .accessibilityElement(children: .combine)
    }
}

/// 使用普通行让长图和“查看成绩”能定位到屏幕外的卡片。
struct GradeGrid<Card: View>: View
{
    let records: [AcademicRecord]
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var card: (AcademicRecord, Grade) -> Card

    var body: some View
    {
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        VStack(spacing: 9)
        {
            ForEach(Array(stride(from: 0, to: records.count, by: columns)), id: \.self)
            { index in
                HStack(alignment: .top, spacing: 9)
                {
                    cell(index)
                    if columns == 2 { cell(index + 1) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func cell(_ index: Int) -> some View
    {
        if index < records.count, let grade = records[index].grade {
            card(records[index], grade).frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}

private extension View
{
    func gradeFocus(_ grade: Grade, focusedID: UUID?, pinnedCopy: Bool) -> some View
    {
        overlay {
            if !pinnedCopy, let focusedID, focusedID == grade.recordID {
                RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.accentColor, lineWidth: 2)
            }
        }
        .id(pinnedCopy ? "pinned-\(grade.id)" : grade.id)
    }
}
