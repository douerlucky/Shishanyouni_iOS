import Foundation
import Testing
@testable import shishanyouni

struct AccountGradeTests
{
    @Test("按九月学年切换估算年级")
    func estimatesGrade()
    {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let august = calendar.date(from: DateComponents(year: 2026, month: 8, day: 31))!
        let september = calendar.date(from: DateComponents(year: 2026, month: 9, day: 1))!
        #expect(AccountGrade.title(for: "2023307210124", at: august, calendar: calendar) == "大三")
        #expect(AccountGrade.title(for: "2023307210124", at: september, calendar: calendar) == "大四")
        #expect(AccountGrade.title(for: "guest", at: september, calendar: calendar) == nil)
        #expect(AccountGrade.title(for: "2017307210124", at: september, calendar: calendar) == nil)
    }
}
