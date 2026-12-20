import Foundation

/// 账号可选的在校时间范围。课表和学业各自管理选择，只共用这套日期规则。
struct StudyPeriod: Equatable
{
    static let durations = 2...5
    static let defaultDuration = 5

    let enrollmentYear: Int
    let duration: Int
    let latestYear: Int
    let latestTerm: Int

    init(username: String, duration: Int = StudyPeriod.defaultDuration,
         date: Date = Date(), calendar: Calendar = .school)
    {
        let current = Self.currentSemester(on: date, calendar: calendar)
        let length = Self.durations.contains(duration) ? duration : Self.defaultDuration
        let prefix = username.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4)
        // 访客或学号不含有效入学年份时，提供截至本学年的最近几个学年。
        let first = Int(prefix).flatMap { $0 >= 1990 && $0 <= current.year ? $0 : nil }
            ?? (current.year - length + 1)
        self.enrollmentYear = first
        self.duration = length
        self.latestYear = min(first + length - 1, current.year)
        self.latestTerm = latestYear == current.year ? current.term : 2
    }

    var years: [Int] { Array(enrollmentYear...latestYear) }

    func terms(in year: Int) -> [Int]
    {
        guard (enrollmentYear...latestYear).contains(year) else { return [] }
        return year == latestYear && latestTerm == 1 ? [1] : [1, 2]
    }

    func contains(year: Int, term: Int) -> Bool
    {
        terms(in: year).contains(term)
    }

    /// 9 月 1 日进入新学年，次年 2 月 1 日进入下学期。
    static func currentSemester(on date: Date, calendar: Calendar = .school) -> (year: Int, term: Int)
    {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        return (month >= 9 ? year : year - 1, month >= 9 || month == 1 ? 1 : 2)
    }
}
