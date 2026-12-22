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

    /// 课表、学业与小组件共用的学期简称。
    static func shortSemesterTitle(year: Int, term: Int) -> String
    {
        String(format: "%02d–%02d", year % 100, (year + 1) % 100) + (term == 1 ? " 一" : " 二")
    }

    /// 年级和体测学年沿用 9 月换年，不随课表提前开放。
    static func academicYear(on date: Date, calendar: Calendar = .school) -> Int
    {
        let year = calendar.component(.year, from: date)
        return calendar.component(.month, from: date) >= 9 ? year : year - 1
    }

    /// 8 月 15 日开放新学年，次年 1 月 15 日开放第二学期。教学周仍以各学期实际开学日为准。
    static func currentSemester(on date: Date, calendar: Calendar = .school) -> (year: Int, term: Int)
    {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        if month > 8 || (month == 8 && day >= 15) { return (year, 1) }
        if month == 1 && day < 15 { return (year - 1, 1) }
        return (year - 1, 2)
    }
}
