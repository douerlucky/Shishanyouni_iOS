import Foundation

/// 一个学期独立保存的课表。
struct SemesterTimetable: Codable, Equatable, Identifiable
{
    static let defaultTotalWeeks = 20

    /// 学年起始年份。
    let year: Int
    /// 1 为第一学期，2 为第二学期。
    let term: Int
    /// 第一教学周的周一。
    var startDate: Date?
    /// 学期教学周数，供周次菜单使用。日期浏览不受此值限制。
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

    /// 旧版整学期导入以 20 周兜底。短学期按实际排课推算，手动课也可延长菜单。
    var effectiveTotalWeeks: Int
    {
        let lastWeek = courses.lazy.flatMap(\.weekList).max() ?? 0
        if totalWeeks == Self.defaultTotalWeeks, importSource != nil,
           lastWeek > 0, courses.contains(where: { !$0.isManual })
        {
            return lastWeek
        }
        return max(totalWeeks, lastWeek, 1)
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

    static func normalizedStartDate(_ date: Date, calendar: Calendar = .school) -> Date
    {
        TeachingWeek.monday(of: date, calendar: calendar) ?? date
    }

    /// 某一天属于第几教学周；未设置开学日期时为空。
    /// 返回值允许小于 1 或超过总周数，供页面显示开学倒计时等场景使用。
    func academicWeek(
        on date: Date = Date(),
        calendar: Calendar = .school
    ) -> Int?
    {
        guard let startDate else { return nil }
        return TeachingWeek.number(on: date, since: startDate, calendar: calendar)
    }

    /// 课表浏览可跟随本学期的自然周，涵盖开学前和最后一次排课后的考试周。
    /// 其他页面默认只取教学周，往年课表也不会把今天算作第几十周。
    func currentWeek(
        on date: Date = Date(),
        calendar: Calendar = .school,
        includingBreaks: Bool = false
    ) -> Int?
    {
        guard let week = academicWeek(on: date, calendar: calendar) else { return nil }
        if includingBreaks, semester == CurriculumSemester.inferred(on: date, calendar: calendar)
        {
            return week
        }
        return (1 ... effectiveTotalWeeks).contains(week) ? week : nil
    }

    /// 导入只能推算最后排课周，实际已到的考试周也应可选。
    func selectableWeeks(on date: Date = Date()) -> ClosedRange<Int>
    {
        let current = currentWeek(on: date, includingBreaks: true)
        return 1 ... max(effectiveTotalWeeks, current ?? 1)
    }

    /// 第 `week` 教学周的周一；允许负数和超出总周数，用于跨周浏览。
    func weekStartDate(
        for week: Int,
        calendar: Calendar = .school
    ) -> Date?
    {
        guard let startDate else { return nil }
        return TeachingWeek.start(of: week, since: startDate, calendar: calendar)
    }

    /// 页头和导出图片使用同一组日期，跨越首末教学周仍可按周翻页。
    func dates(forWeek week: Int, calendar: Calendar = .school) -> [Date]
    {
        guard let monday = weekStartDate(for: week, calendar: calendar) else { return [] }
        return (0 ..< 7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }
}

extension Notification.Name
{
    /// 当前学期或当前学期课表已变化，依赖当前学期的页面应重新读取。
    static let curriculumCurrentTimetableDidChange = Notification.Name("curriculumCurrentTimetableDidChange")
}
