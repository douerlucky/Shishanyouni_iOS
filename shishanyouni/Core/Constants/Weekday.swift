import Foundation

/// 课程和表头从周一开始。0 代表没有固定时段，不对应任何一天。
enum Weekday
{
    static let short = ["一", "二", "三", "四", "五", "六", "日"]
    static let full = short.map { "周" + $0 }

    static func title(for day: Int, prefix: String = "周") -> String?
    {
        guard (1...7).contains(day) else { return nil }
        return prefix + short[day - 1]
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter
    }()

    static func dateTitle(for date: Date) -> String
    {
        dateFormatter.string(from: date)
    }

    /// Calendar 的 weekday 从周日开始，设置 firstWeekday 不会改变编号。
    static func number(on date: Date, calendar: Calendar) -> Int
    {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }
}
