import Foundation

/// 课表和小组件按学校所在地的周一换周。开学前允许第 0 周和负周次。
enum TeachingWeek
{
    static func monday(of date: Date, calendar: Calendar = .school) -> Date?
    {
        var calendar = calendar
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start
    }

    static func number(on date: Date, since start: Date, calendar: Calendar = .school) -> Int?
    {
        guard let first = monday(of: start, calendar: calendar),
              let current = monday(of: date, calendar: calendar),
              let days = calendar.dateComponents([.day], from: first, to: current).day
        else { return nil }
        return days / 7 + 1
    }

    static func start(of week: Int, since start: Date, calendar: Calendar = .school) -> Date?
    {
        guard let first = monday(of: start, calendar: calendar) else { return nil }
        return calendar.date(byAdding: .weekOfYear, value: week - 1, to: first)
    }
}
