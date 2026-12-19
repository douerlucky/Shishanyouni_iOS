import Foundation

/// 一个学期独立保存的课表。
struct SemesterTimetable: Codable, Equatable, Identifiable
{
    static let defaultTotalWeeks = 20

    /// 学年起始年份。
    let year: Int
    /// 1 上学期，2 下学期。
    let term: Int
    /// 第一教学周的周一。
    var startDate: Date?
    /// 可浏览的教学周数。
    var totalWeeks: Int
    var courses: [Course]
    var importSource: CurriculumImportSource?
    /// 最近一次成功导入的时间；手动编辑不会覆盖它。
    var importedAt: Date?

    /// 课表模块内部的学期键，由外层的 year/term 计算得出。
    var semester: CurriculumSemester
    {
        CurriculumSemester(year: year, term: term)
    }

    var id: CurriculumSemester { semester }

    /// 课程周次可能超出默认值，浏览范围至少覆盖所有已排课程。
    var effectiveTotalWeeks: Int
    {
        max(totalWeeks, courses.flatMap(\.weekList).max() ?? 0, 1)
    }

    init(
        year: Int,
        term: Int,
        startDate: Date? = nil,
        totalWeeks: Int = SemesterTimetable.defaultTotalWeeks,
        courses: [Course] = [],
        importSource: CurriculumImportSource? = nil,
        importedAt: Date? = nil
    )
    {
        self.year = year
        self.term = term
        self.startDate = startDate
        self.totalWeeks = totalWeeks
        self.courses = courses
        self.importSource = importSource
        self.importedAt = importedAt
    }

    init(
        semester: CurriculumSemester,
        startDate: Date? = nil,
        totalWeeks: Int = SemesterTimetable.defaultTotalWeeks,
        courses: [Course] = [],
        importSource: CurriculumImportSource? = nil,
        importedAt: Date? = nil
    )
    {
        self.init(
            year: semester.year,
            term: semester.term,
            startDate: startDate,
            totalWeeks: totalWeeks,
            courses: courses,
            importSource: importSource,
            importedAt: importedAt
        )
    }

    /// 学校所在地的日历：周一开始，使用上海时区。
    static func schoolCalendar() -> Calendar
    {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }

    static func monday(of date: Date, calendar: Calendar = schoolCalendar()) -> Date?
    {
        var calendar = calendar
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start
    }

    static func normalizedStartDate(_ date: Date, calendar: Calendar = schoolCalendar()) -> Date
    {
        monday(of: date, calendar: calendar) ?? date
    }

    /// 某一天属于第几教学周；未设置开学日期时为空。
    /// 返回值允许小于 1 或超过总周数，供页面显示开学倒计时等场景使用。
    func academicWeek(
        on date: Date = Date(),
        calendar: Calendar = SemesterTimetable.schoolCalendar()
    ) -> Int?
    {
        guard let startDate,
              let firstMonday = Self.monday(of: startDate, calendar: calendar),
              let currentMonday = Self.monday(of: date, calendar: calendar)
        else { return nil }

        let days = calendar.dateComponents([.day], from: firstMonday, to: currentMonday).day ?? 0
        return days / 7 + 1
    }

    /// 当前教学周：缺开学日或超出教学周范围时为空。
    func currentWeek(
        on date: Date = Date(),
        calendar: Calendar = SemesterTimetable.schoolCalendar()
    ) -> Int?
    {
        guard let week = academicWeek(on: date, calendar: calendar),
              (1 ... effectiveTotalWeeks).contains(week)
        else { return nil }
        return week
    }

    /// 第 `week` 教学周的周一；允许负数和超出总周数，用于跨周浏览。
    func weekStartDate(
        for week: Int,
        calendar: Calendar = SemesterTimetable.schoolCalendar()
    ) -> Date?
    {
        guard let startDate,
              let firstMonday = Self.monday(of: startDate, calendar: calendar)
        else { return nil }
        return calendar.date(byAdding: .weekOfYear, value: week - 1, to: firstMonday)
    }
}

extension Notification.Name
{
    /// 当前学期或当前学期课表已变化，依赖当前学期的页面应重新读取。
    static let curriculumCurrentTimetableDidChange = Notification.Name("curriculumCurrentTimetableDidChange")
}
