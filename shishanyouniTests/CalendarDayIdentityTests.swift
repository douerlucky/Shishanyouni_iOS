import Foundation
import Testing
@testable import shishanyouni

struct CalendarDayIdentityTests
{
    @Test("日期格重新生成或事件数量变化时保持相同身份")
    func sameDateRetainsIdentity()
    {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let original = DayInfo(date: date, day: 14, isCurrentMonth: true, isToday: false)
        let refreshed = DayInfo(
            date: date,
            day: 14,
            isCurrentMonth: true,
            isToday: true,
            schoolEventCount: 2,
            personalEventCount: 1
        )

        #expect(original.id == refreshed.id)
    }

    @Test("相邻日期不会共用日期格身份")
    func differentDatesHaveDistinctIdentities()
    {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let first = DayInfo(date: date, day: 14, isCurrentMonth: true, isToday: false)
        let second = DayInfo(date: date.addingTimeInterval(86_400), day: 15, isCurrentMonth: true, isToday: false)

        #expect(first.id != second.id)
    }
}
