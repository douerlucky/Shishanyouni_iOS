import Foundation

extension Calendar
{
    /// 学期、教学周、课表和小组件都按学校所在地换日。个人日程仍用设备日历。
    static let school: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        return calendar
    }()
}
