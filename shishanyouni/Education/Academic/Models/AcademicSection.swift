import Foundation

/// 屏幕与长图使用相同分组。折叠仅影响展示，不会改变统计或下载范围。
struct AcademicSection: Identifiable
{
    let id: AcademicPeriod
    let records: [AcademicRecord]

    var courseGrades: [Grade] { records.filter { $0.kind == .course }.compactMap(\.grade) }

    var manualGrades: [AcademicRecord] {
        records.filter { $0.kind == .other && $0.grade != nil }
    }

    var schoolGrades: Self? {
        let items = records.filter { $0.kind == .course && $0.grade != nil }
        return items.isEmpty ? nil : Self(id: id, records: items)
    }

    /// 分析和下载只使用勾选的校内成绩。手动成绩保留在长图中，不参与统计。
    var selectedGrades: Self? {
        let selected = records.filter { record in
            guard let grade = record.grade else { return false }
            return record.kind == .other || grade.countsTowardGPA
        }
        return selected.isEmpty ? nil : Self(id: id, records: selected)
    }

    struct ExamRow: Identifiable
    {
        let record: AcademicRecord
        let exam: Exam
        let start: Date?
        var id: String { "\(record.id)-\(exam.id)" }
    }

    func examRows(now: Date = Date(), pinnedOnly: Bool = false) -> [ExamRow]
    {
        records.flatMap { record in
            record.exams.compactMap { exam -> ExamRow? in
                if pinnedOnly && !exam.isPinned { return nil }
                return ExamRow(record: record, exam: exam, start: exam.startTime)
            }
        }.sorted { lhs, rhs in
            guard let left = lhs.start else { return false }
            guard let right = rhs.start else { return true }
            if (left >= now) != (right >= now) { return left >= now }
            return left >= now ? left < right : left > right
        }
    }
}

extension Academic
{
    func sections(for kind: AcademicQueryKind, year: Int? = nil, term: Int? = nil,
                  search: String = "") -> [AcademicSection]
    {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ text: String?) -> Bool { text?.localizedStandardContains(keyword) == true }

        let visible = records.compactMap { record -> AcademicRecord? in
            guard year == nil || record.year == year,
                  term == nil || term == 0 || record.term == term else { return nil }
            let match = keyword.isEmpty || matches(record.name) || matches(record.courseCode)
            switch kind {
            case .exam:
                guard !record.exams.isEmpty else { return nil }
                if match { return record }
                // 搜索“期中”或考场时，同一门课的其他场次不应混入结果。
                var result = record
                result.exams = record.exams.filter {
                    matches($0.kcmc) || matches($0.type) || matches($0.location) || matches($0.kssj)
                }
                return result.exams.isEmpty ? nil : result
            case .grade:
                guard let grade = record.grade else { return nil }
                return match || matches(grade.kcmc) || matches(grade.jsxm) ? record : nil
            }
        }
        return Dictionary(grouping: visible, by: \.period)
            .map { AcademicSection(id: $0.key, records: $0.value) }
            .sorted { $0.id > $1.id }
    }
}
