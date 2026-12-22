import Foundation

// MARK: - 归档与合并

extension Academic
{
    mutating func importExams(_ exams: [Exam], year: Int, term: Int, source: ExamQuerySource, at date: Date) throws
    {
        try markQuery(.exam, year: year, term: term, source: source.academicSource, at: date)
        for var exam in exams {
            exam.querySource = source
            let code = clean(exam.kch)
            let classID = clean(exam.jxb_id)
            let semester = courseIndices(year: year, term: term)
            let match = courseIndex(in: semester, code: code, classID: classID)
            // 旧考试可能没有课程号。只能凭完整场次识别重复排考，不能据此关联同名成绩。
            let repeated = existingSession(exam, in: semester)
            let index = match ?? repeated ?? appendRecord(name: exam.kcmc, year: year, term: term)
            var record = records[index]
            // 新版本首次拿到课程号时，把旧版已归档的同一场考试移到已匹配的成绩下。
            if let repeated, repeated != index, records[repeated].grade == nil,
               let old = records[repeated].exams.firstIndex(where: { $0.sameSession(as: exam) }) {
                record.exams.append(records[repeated].exams.remove(at: old))
            }
            record.supplement(code: code, classID: classID, credits: exam.xf)
            // 课程归属明确时，学校调整考场属于一次更新。旧排考缺少标识时仍要核对考场。
            // 若时间变更，只有同一课程下唯一的同类型场次才可判定为改期，
            // 多场同类型考试保留原记录，避免把补考误合并。
            let previousIndex = record.exams.firstIndex(where: { $0.sameSession(as: exam, checkRoom: match == nil) })
                ?? rescheduledSessionIndex(for: exam, in: record.exams)
            if let previous = previousIndex {
                let old = record.exams[previous]
                exam.localID = old.localID
                exam.isPinned = old.isPinned
                exam.cdmc = clean(exam.cdmc) ?? old.cdmc
                let changedRoom = clean(old.cdmc) != nil && clean(old.cdmc) != clean(exam.cdmc)
                exam.zwh = clean(exam.zwh) ?? (changedRoom ? nil : old.zwh)
                exam.xf = clean(exam.xf) ?? old.xf
                exam.kch = code ?? old.kch
                exam.jxb_id = classID ?? old.jxb_id
                record.exams[previous] = exam
            } else {
                exam.localID = UUID()
                exam.isPinned = false
                record.exams.append(exam)
            }
            records[index] = record
            if let repeated, repeated != index, records[repeated].exams.isEmpty, records[repeated].grade == nil {
                records.remove(at: repeated)
            }
        }
        separateAmbiguousExams(year: year, term: term)
    }

    /// 返回本次接口实际命中的记录，补查组成时不触及同学期的其他存档。
    @discardableResult
    mutating func importGrades(_ grades: [Grade], year: Int, term: Int, source: GradeQuerySource, at date: Date) throws -> Set<UUID>
    {
        try markQuery(.grade, year: year, term: term, source: source.academicSource, at: date)
        let byCode = Dictionary(grouping: grades, by: { clean($0.kch) })
        var used = Set<UUID>()
        for var grade in grades {
            let code = clean(grade.kch)
            let classID = clean(grade.jxb_id)
            let candidates = byCode[code] ?? []
            // 相同课程号重复出现时，只有教学班冲突才阻止按课程号更新总评。
            let ambiguous = candidates.contains { clean($0.jxb_id) != classID }
            let semester = courseIndices(year: year, term: term)
            var match = courseIndex(in: semester, code: code, classID: classID, allowCode: !ambiguous)
            if match == nil {
                // 只去重同一来源的完全相同返回项，不以名称或成绩猜测考试关联。
                match = semester.first { index in
                    let candidate = records[index]
                    guard !used.contains(candidate.id), candidate.courseCode == code,
                          candidate.teachingClassID == classID, let old = candidate.grade
                    else { return false }
                    return old.effectiveQuerySource == source && old.kcmc == grade.kcmc && old.jsxm == grade.jsxm
                        && equivalent(old.cj, grade.cj) && equivalent(old.xf, grade.xf) && equivalent(old.jd, grade.jd)
                }
            }
            let index = match ?? appendRecord(name: grade.kcmc, year: year, term: term)
            used.insert(records[index].id)
            var record = records[index]
            record.supplement(code: code, classID: classID, credits: grade.xf)
            record.name = grade.kcmc
            grade.recordID = record.id
            // 用户的选择跟随同一条修读记录，跨来源重导和学校改分都保留。
            grade.isPinned = record.grade?.isPinned
            grade.includedInGPA = record.grade?.includedInGPA
            grade.querySource = source
            grade.xnm = String(year)
            grade.xqm = String(term)
            grade.kch = record.courseCode
            // 保留成绩接口能确认的教学班，避免把仅由排考推断的班号写进成绩。
            grade.teachingClassID = classID ?? record.grade?.teachingClassID
            if let old = record.grade {
                if equivalent(old.cj, grade.cj) {
                    if grade.detailComponents.isEmpty { grade.components = old.components }
                    grade.bfzcj = clean(grade.bfzcj) ?? old.bfzcj
                    if clean(grade.jd) == nil { grade.jd = old.jd }
                }
                grade.xh_id = clean(grade.xh_id) ?? old.xh_id
                grade.kcxzmc = clean(grade.kcxzmc) ?? old.kcxzmc
                if clean(grade.xf) == nil { grade.xf = old.xf }
            }
            record.grade = grade
            records[index] = record
        }
        separateAmbiguousExams(year: year, term: term)
        return used
    }

    /// 后续查询可能补出同一课程的另一个教学班。这时撤回仅靠课程号推断的关联。
    private mutating func separateAmbiguousExams(year: Int, term: Int)
    {
        let semester = courseIndices(year: year, term: term)
        let groups = Dictionary(grouping: semester, by: { records[$0].courseCode })
        for (code, indices) in groups {
            guard let code, Set(indices.compactMap { records[$0].teachingClassID }).count > 1 else { continue }
            for index in indices {
                let record = records[index]
                guard let grade = record.grade, !record.exams.isEmpty else { continue }
                let uncertain = record.exams.filter {
                    grade.teachingClassID == nil || clean($0.jxb_id) != grade.teachingClassID
                }
                guard !uncertain.isEmpty else { continue }
                let ids = Set(uncertain.map(\.id))
                records[index].exams.removeAll { ids.contains($0.id) }
                records[index].teachingClassID = grade.teachingClassID
                for (section, exams) in Dictionary(grouping: uncertain, by: { clean($0.jxb_id) }) {
                    let target = appendRecord(name: record.name, year: year, term: term)
                    records[target].courseCode = code
                    records[target].teachingClassID = section
                    records[target].credits = record.credits
                    records[target].exams = exams
                }
            }
        }
    }

    mutating func saveComponents(_ components: [GradeComponent], for grade: Grade) throws
    {
        guard let id = grade.recordID, let index = records.firstIndex(where: { $0.id == id }),
              let current = records[index].grade, equivalent(current.cj, grade.cj), current.jxb_id == grade.jxb_id
        else { throw AcademicStore.StoreError.missingGrade }
        records[index].grade?.components = components
    }

    /// 成绩分项变化也算更新。切换来源、更新查询时间和补全标识不重复展示。
    func changes(since original: Academic) -> Academic
    {
        let oldExams = Dictionary(original.exams.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let oldGrades = Dictionary(original.courseGrades.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = Academic()
        for var record in records where record.kind == .course {
            record.exams.removeAll { exam in
                guard let old = oldExams[exam.id] else { return false }
                return exam.kcmc == old.kcmc && exam.sameSession(as: old)
                    && exam.cdmc == old.cdmc && exam.zwh == old.zwh && equivalent(exam.xf, old.xf)
            }
            if let grade = record.grade, let old = oldGrades[grade.id],
               grade.kcmc == old.kcmc, equivalent(grade.cj, old.cj),
               equivalent(grade.jd, old.jd), equivalent(grade.xf, old.xf),
               grade.detailComponents == old.detailComponents {
                record.grade = nil
            }
            if !record.exams.isEmpty || record.grade != nil { changed.records.append(record) }
        }
        return changed
    }

    private mutating func markQuery(
        _ kind: AcademicQueryKind, year: Int, term: Int, source: AcademicSource, at date: Date
    ) throws {
        guard AcademicPeriod(year: year, term: term).isValid else { throw AcademicStore.StoreError.invalidPeriod }
        if let index = queries.firstIndex(where: {
            $0.year == year && $0.term == term && $0.kind == kind && $0.source == source
        }) {
            queries[index].updatedAt = max(queries[index].updatedAt, date)
        } else {
            queries.append(AcademicQuery(year: year, term: term, kind: kind, source: source, updatedAt: date))
        }
    }

    private mutating func appendRecord(name: String, year: Int, term: Int) -> Int
    {
        records.append(AcademicRecord(id: UUID(), name: name, year: year, term: term, kind: .course))
        return records.count - 1
    }

    private func courseIndices(year: Int, term: Int) -> [Int]
    {
        records.indices.filter {
            records[$0].kind == .course && records[$0].year == year && records[$0].term == term
        }
    }

    /// 教学班优先。只有同学期的唯一无冲突候选才可用课程号兜底。
    private func courseIndex(in semester: [Int], code: String?, classID: String?, allowCode: Bool = true) -> Int?
    {
        if let classID {
            let exact = semester.filter {
                let record = records[$0]
                return record.teachingClassID == classID &&
                    (code == nil || record.courseCode == nil || record.courseCode == code)
            }
            if !exact.isEmpty { return exact.count == 1 ? exact[0] : nil }
        }
        guard allowCode, let code else { return nil }
        let matches = semester.filter { records[$0].courseCode == code }
        guard matches.count == 1, let index = matches.first,
              classID == nil || records[index].teachingClassID == nil else { return nil }
        return index
    }

    private func existingSession(_ exam: Exam, in semester: [Int]) -> Int?
    {
        let classID = clean(exam.jxb_id)
        let code = clean(exam.kch)
        let matches = semester.filter {
            let record = records[$0]
            guard record.name == exam.kcmc else { return false }
            if let classID, let old = record.teachingClassID, classID != old { return false }
            if let code, let old = record.courseCode, code != old { return false }
            return record.exams.contains { $0.sameSession(as: exam) }
        }
        return matches.count == 1 ? matches[0] : nil
    }
}

/// 两个来源可能分别返回 90 和 90.0。等级成绩仍按原文比较。
private func equivalent(_ lhs: String?, _ rhs: String?) -> Bool
{
    let left = clean(lhs)
    let right = clean(rhs)
    if left == right { return true }
    guard let a = left.flatMap(Double.init), let b = right.flatMap(Double.init) else { return false }
    return a == b
}

private func clean(_ value: String?) -> String?
{
    guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
    return text
}

private extension AcademicRecord
{
    mutating func supplement(code: String?, classID: String?, credits: String?)
    {
        courseCode = courseCode ?? code
        teachingClassID = teachingClassID ?? classID
        if let text = clean(credits), let value = Double(text), value.isFinite { self.credits = value }
    }
}

private extension Academic
{
    func rescheduledSessionIndex(for exam: Exam, in exams: [Exam]) -> Int?
    {
        let candidates = exams.indices.filter { index in
            let old = exams[index]
            guard clean(old.type) == clean(exam.type) else { return false }
            if let oldCode = clean(old.kch), let newCode = clean(exam.kch), oldCode != newCode { return false }
            if let oldClass = clean(old.jxb_id), let newClass = clean(exam.jxb_id), oldClass != newClass { return false }
            return true
        }
        return candidates.count == 1 ? candidates.first : nil
    }
}

private extension Exam
{
    func sameSession(as other: Exam, checkRoom: Bool = true) -> Bool
    {
        guard clean(type) == clean(other.type) else { return false }
        if checkRoom, let a = clean(location), let b = clean(other.location), a != b { return false }
        if kssj == other.kssj { return !kssj.isEmpty }
        guard let startTime else { return false }
        return startTime == other.startTime && endTime == other.endTime
    }
}
