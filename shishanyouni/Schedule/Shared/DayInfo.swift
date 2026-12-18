import Foundation

struct DayInfo: Identifiable {
    // 日期格每次重建仍代表同一天，使用日期保持 SwiftUI 身份稳定。
    var id: Date { date }
    let date: Date
    let day: Int
    let isCurrentMonth: Bool
    let isToday: Bool

    var schoolEventCount: Int = 0
    var personalEventCount: Int = 0
    var hasSchoolEvent: Bool { schoolEventCount > 0 }
    var hasPersonalEvent: Bool { personalEventCount > 0 }
}
