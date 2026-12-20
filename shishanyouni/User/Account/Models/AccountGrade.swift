import Foundation

/// 根据学号前四位估算本科年级；无法确定时不猜测。
enum AccountGrade
{
    static let titles = ["大一", "大二", "大三", "大四", "大五"]

    static func title(for username: String, at date: Date = Date(), calendar: Calendar = .school) -> String?
    {
        guard username.count >= 8, username.allSatisfy(\.isNumber),
              let enrollmentYear = Int(username.prefix(4)), (2000...2100).contains(enrollmentYear) else { return nil }
        let level = StudyPeriod.currentSemester(on: date, calendar: calendar).year - enrollmentYear + 1
        return (1...titles.count).contains(level) ? titles[level - 1] : nil
    }
}
