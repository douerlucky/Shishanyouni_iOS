import Foundation

/// 学业页、导入和手动录入共用同一个学期，term 统一为 1 或 2。
struct AcademicPeriod: Hashable, Comparable
{
    let year: Int
    let term: Int

    var isValid: Bool { (1990...9999).contains(year) && (1...2).contains(term) }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.term) < (rhs.year, rhs.term)
    }

    var title: String {
        String(format: "%02d–%02d", year % 100, (year + 1) % 100) + (term == 1 ? " 上" : " 下")
    }

    static func current(on date: Date = Date(), calendar: Calendar = .school) -> Self
    {
        let current = StudyPeriod.currentSemester(on: date, calendar: calendar)
        return Self(year: current.year, term: current.term)
    }

    /// 录入历史考试时，日期从对应学期开始，避免默认把今天的考试记到往年。
    func initialExamStart(now: Date = Date()) -> Date
    {
        let calendar = Calendar(identifier: .gregorian)
        if self == Self.current(on: now) {
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: now) ?? now
        }
        let firstDay = DateComponents(year: term == 1 ? year : year + 1, month: term == 1 ? 9 : 2, day: 1, hour: 9)
        return calendar.date(from: firstDay) ?? now
    }

    static func options(in study: StudyPeriod) -> [Self]
    {
        study.years.reversed().flatMap { year in
            study.terms(in: year).reversed().map { Self(year: year, term: $0) }
        }
    }
}

// 学业筛选保存具体学期，未设置表示全部学期，与课表选择互不影响。
extension AcademicPeriod: RawRepresentable
{
    var rawValue: String { "\(year)-\(term)" }

    init?(rawValue: String)
    {
        let parts = rawValue.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, let year = Int(parts[0]), let term = Int(parts[1]) else { return nil }
        self.init(year: year, term: term)
        guard isValid else { return nil }
    }
}

extension AcademicRecord
{
    var period: AcademicPeriod { AcademicPeriod(year: year, term: term) }
}

/// 学年、学期均为空时导入全部。只选学年时导入当年已经开始的学期。
struct AcademicImportRange: Equatable
{
    var year: Int?
    var term: Int?

    var title: String {
        guard let year else { return "全部学期" }
        if let term { return AcademicPeriod(year: year, term: term).title }
        return String(format: "%02d–%02d 全年", year % 100, (year + 1) % 100)
    }

    mutating func selectYear(_ year: Int?, in study: StudyPeriod)
    {
        guard let year else { self = Self(); return }
        let terms = study.terms(in: year)
        guard !terms.isEmpty else {
            self = Self(year: study.latestYear, term: study.latestTerm)
            return
        }
        self.year = year
        if terms.count == 1 { term = terms.first }
    }

    func semesters(in study: StudyPeriod) throws -> [AcademicPeriod]
    {
        let periods = AcademicPeriod.options(in: study).reversed().filter {
            (year == nil || $0.year == year) && (term == nil || $0.term == term)
        }
        guard !periods.isEmpty, year != nil || term == nil else { throw AcademicStore.StoreError.invalidPeriod }
        return periods
    }
}
