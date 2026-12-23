import Foundation

/// 表单只持有草稿。保存时按原 ID 核对来源，一次写入考试和成绩。
struct ManualAcademicEntry
{
    let id: UUID?
    var period: AcademicPeriod
    var name: String
    var hasExam: Bool
    var start: Date
    var end: Date
    var location: String
    var seat: String
    var score: String
    var fullScore: String
    var isPinned: Bool

    init(period: AcademicPeriod, record: AcademicRecord? = nil, hasExam: Bool = true)
    {
        let exam = record?.exams.first
        id = record?.id
        self.period = record?.period ?? period
        name = record?.name ?? ""
        self.hasExam = record == nil ? hasExam : exam != nil
        start = exam?.startTime ?? period.initialExamStart()
        end = exam?.endTime ?? start.addingTimeInterval(7200)
        location = exam?.location ?? ""
        seat = exam?.seatNumber ?? ""
        score = record?.grade?.cj ?? ""
        fullScore = record?.grade?.fullScore ?? ""
        isPinned = record?.grade?.isPinned == true
    }
}

extension Academic
{
    private func manualIndex(_ id: UUID) throws -> Int
    {
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw AcademicStore.StoreError.unavailableRecord
        }
        guard records[index].kind == .other else { throw AcademicStore.StoreError.schoolRecord }
        return index
    }

    @discardableResult
    mutating func saveManualEntry(_ entry: ManualAcademicEntry) throws -> UUID
    {
        func nonEmpty(_ field: String) -> String? {
            let value = field.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }

        let index = try entry.id.map(manualIndex)
        guard entry.period.isValid else { throw AcademicStore.StoreError.invalidPeriod }
        guard let name = nonEmpty(entry.name) else { throw AcademicStore.StoreError.invalidEntry }
        var record = AcademicRecord(id: entry.id ?? UUID(), name: name, year: entry.period.year,
                                    term: entry.period.term, kind: .other)
        if entry.hasExam {
            // 手动录入的日期按学校时区（Asia/Shanghai）判断同一天，不随设备时区漂移。
            let calendar = Calendar.school
            guard calendar.isDate(entry.start, inSameDayAs: entry.end),
                  calendar.compare(entry.start, to: entry.end, toGranularity: .minute) == .orderedAscending
            else { throw AcademicStore.StoreError.invalidTime }
            var exam = Exam(manualName: name, start: entry.start, end: entry.end,
                            location: nonEmpty(entry.location), seat: nonEmpty(entry.seat))
            if let index, let old = records[index].exams.first {
                exam.localID = old.localID
                exam.isPinned = old.isPinned
            }
            record.exams = [exam]
        }

        let fullScore = nonEmpty(entry.fullScore)
        if let score = nonEmpty(entry.score) {
            if let fullScore {
                guard let maximum = Double(fullScore), maximum.isFinite, maximum > 0,
                      let value = Double(score), (0...maximum).contains(value)
                else { throw AcademicStore.StoreError.invalidScore }
            } else if let value = Double(score), !value.isFinite || value < 0 {
                throw AcademicStore.StoreError.invalidScore
            }
            var grade = Grade(manualScore: score, for: record)
            grade.fullScore = fullScore
            grade.isPinned = entry.isPinned
            record.grade = grade
        } else if !entry.hasExam || fullScore != nil || entry.isPinned {
            throw AcademicStore.StoreError.invalidEntry
        }

        if let index {
            // 已有的考试或成绩只能从对应卡片确认删除。
            guard records[index].exams.isEmpty || entry.hasExam,
                  records[index].grade == nil || record.grade != nil
            else { throw AcademicStore.StoreError.invalidEntry }
            records[index] = record
        } else {
            records.append(record)
        }
        return record.id
    }
}
