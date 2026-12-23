import Foundation
import Testing
@testable import shishanyouni

/// CS-3 回归：重复实例的「先跳后走」必须与旧的逐次循环等价（含 count / untilDate / 各频率）。
struct SchedulePerformanceFixTests
{
    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date
    {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = hour
        return Calendar.current.date(from: c) ?? Date()
    }

    private func makeEvent(start: Date, frequency: RepeatFrequency, interval: Int = 1,
                           endCondition: RepeatEndCondition = .never) -> Event
    {
        Event(title: "重复测试", date: start, category: .todo,
              repeatRule: RepeatRule(frequency: frequency, interval: interval, endCondition: endCondition))
    }

    /// 旧实现的逐次循环（作为等价性基准）。
    private func legacyDates(_ event: Event, in range: ClosedRange<Date>) -> [Date]
    {
        guard let rule = event.repeatRule else { return range.contains(event.date) ? [event.date] : [] }
        var result: [Date] = []
        var current = event.date
        var count = 0
        let calendar = Calendar.current
        func next(_ d: Date) -> Date? {
            switch rule.frequency {
            case .daily: return calendar.date(byAdding: .day, value: rule.interval, to: d)
            case .weekly: return calendar.date(byAdding: .day, value: 7 * rule.interval, to: d)
            case .biweekly: return calendar.date(byAdding: .day, value: 14 * rule.interval, to: d)
            case .monthly: return calendar.date(byAdding: .month, value: rule.interval, to: d)
            case .custom: return calendar.date(byAdding: .day, value: rule.interval, to: d)
            }
        }
        while current <= range.upperBound {
            if current >= range.lowerBound { result.append(current) }
            guard let n = next(current) else { break }
            switch rule.endCondition {
            case .never: break
            case .untilDate(let until): if n > until { return result }
            case .count(let c): count += 1; if count >= c { return result }
            }
            current = n
        }
        return result
    }

    @Test("每天重复一年后仍与旧实现等价，并可用 completion 快照")
    func dailyRepeatsMatchLegacy()
    {
        let event = makeEvent(start: date(2024, 1, 1), frequency: .daily)
        let range = date(2025, 1, 1) ... date(2025, 1, 5, hour: 23)
        let actual = event.instances(in: range, completions: [:]).map(\.date)
        #expect(actual == legacyDates(event, in: range))
        #expect(actual.count == 5)
        #expect(actual.first == date(2025, 1, 1))
        #expect(actual.last == date(2025, 1, 5))
    }

    @Test("count 与 untilDate 边界在快进后仍正确")
    func countAndUntilBoundaries()
    {
        let countEvent = makeEvent(start: date(2024, 1, 1), frequency: .weekly, endCondition: .count(3))
        let countRange = date(2025, 1, 1) ... date(2025, 3, 1)
        #expect(countEvent.instances(in: countRange, completions: [:]).isEmpty)

        let untilEvent = makeEvent(start: date(2024, 1, 1), frequency: .weekly,
                                   endCondition: .untilDate(date(2024, 2, 1)))
        let untilRange = date(2025, 1, 1) ... date(2025, 3, 1)
        #expect(untilEvent.instances(in: untilRange, completions: [:]).isEmpty)
    }

    @Test("各频率的区间展开与旧实现等价")
    func allFrequenciesMatchLegacy()
    {
        let start = date(2024, 1, 31)
        let ranges: [ClosedRange<Date>] = [
            date(2024, 1, 1) ... date(2024, 12, 31),
            date(2025, 2, 1) ... date(2025, 8, 1),
            date(2026, 1, 1) ... date(2026, 6, 30),
        ]
        for frequency in RepeatFrequency.allCases
        {
            for interval in [1, 2, 3]
            {
                let event = makeEvent(start: start, frequency: frequency, interval: interval)
                for range in ranges
                {
                    let actual = event.instances(in: range, completions: [:]).map(\.date)
                    #expect(actual == legacyDates(event, in: range),
                            "frequency=\(frequency), interval=\(interval), range=\(range)")
                }
            }
        }
    }

    @Test("completionKey 与旧 DateFormatter 输出保持一致")
    func completionKeyMatchesLegacyFormat()
    {
        let id = UUID()
        let date = date(2026, 9, 1, hour: 12)
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let legacy = "\(id.uuidString)_\(fmt.string(from: date))"
        #expect(EventStore.completionKey(for: id, date: date) == legacy)
    }

    @Test("completion 快照决定 isCompleted，不再读 UserDefaults")
    func completionSnapshotIsUsed()
    {
        let event = makeEvent(start: date(2025, 1, 1), frequency: .daily)
        let key = EventStore.completionKey(for: event.id, date: date(2025, 1, 2))
        let instances = event.instances(in: date(2025, 1, 1) ... date(2025, 1, 3, hour: 23),
                                       completions: [key: true])
        #expect(instances.count == 3)
        #expect(instances[1].isCompleted)
        #expect(!instances[0].isCompleted)
    }
}
