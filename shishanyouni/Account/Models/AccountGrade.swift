import Foundation

/// 根据学号前四位估算本科年级；无法确定时不猜测。
enum AccountGrade
{
    static func title(for username: String, at date: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> String?
    {
        guard username.count >= 8, username.allSatisfy(\.isNumber),
              let enrollmentYear = Int(username.prefix(4)), (2000...2100).contains(enrollmentYear) else { return nil }
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let level = year - enrollmentYear + (month >= 9 ? 1 : 0)
        let titles = ["大一", "大二", "大三", "大四", "大五"]
        return (1...titles.count).contains(level) ? titles[level - 1] : nil
    }
}
