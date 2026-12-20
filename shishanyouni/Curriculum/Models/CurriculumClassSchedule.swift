import Foundation

/// 正式起止时间用于排课、提醒和日历。预备铃只用于时间轴高亮。
struct CurriculumClassPeriod: Identifiable
{
    let number: Int
    let startHour: Int
    let startMinute: Int
    let endHour: Int
    let endMinute: Int
    let highlightMinute: Int

    var id: Int { number }
    var title: String { CurriculumClassSchedule.timeAxisTitle(for: number) }
    var startTime: String { String(format: "%d:%02d", startHour, startMinute) }
    var endTime: String { String(format: "%d:%02d", endHour, endMinute) }

    init(_ number: Int, start: (Int, Int), end: (Int, Int), highlight: (Int, Int)? = nil)
    {
        self.number = number
        (startHour, startMinute) = start
        (endHour, endMinute) = end
        let bell = highlight ?? start
        highlightMinute = bell.0 * 60 + bell.1
    }
}

/// 主 App 和小组件只需用这些字段判断同一天课程的重叠和显示顺序。
protocol TimetableSlot: Identifiable
{
    var start: Int { get }
    var step: Int { get }
    var priority: Int? { get }
    var isManual: Bool { get }
}

extension TimetableSlot
{
    var endPeriod: Int { start + step - 1 }
    var displayPriority: Int { priority ?? 0 }
}

enum CurriculumClassSchedule
{
    // 保留教务系统的 1–12 编号，中午和傍晚只影响显示顺序。
    static let noonPeriod = 13
    static let eveningPeriod = 14

    static let periods: [CurriculumClassPeriod] = [
        .init(1, start: (8, 0), end: (8, 45), highlight: (7, 30)),
        .init(2, start: (8, 55), end: (9, 40), highlight: (8, 45)),
        .init(3, start: (10, 0), end: (10, 45), highlight: (9, 40)),
        .init(4, start: (10, 55), end: (11, 40), highlight: (10, 45)),
        .init(noonPeriod, start: (11, 40), end: (14, 30)),
        .init(5, start: (14, 30), end: (15, 15), highlight: (14, 0)),
        .init(6, start: (15, 25), end: (16, 10), highlight: (15, 15)),
        .init(7, start: (16, 30), end: (17, 15), highlight: (16, 10)),
        .init(8, start: (17, 25), end: (18, 10), highlight: (17, 15)),
        .init(eveningPeriod, start: (18, 10), end: (19, 0)),
        .init(9, start: (19, 0), end: (19, 45), highlight: (18, 30)),
        .init(10, start: (19, 50), end: (20, 35), highlight: (19, 45)),
        .init(11, start: (20, 40), end: (21, 25), highlight: (20, 35)),
        .init(12, start: (21, 30), end: (22, 15), highlight: (21, 25)),
    ]
    static let displayOrder = periods.map(\.number)

    static func period(number: Int) -> CurriculumClassPeriod?
    {
        periods.first { $0.number == number }
    }

    static func highlightedPeriod(at date: Date, visible: [Int] = displayOrder) -> Int?
    {
        let calendar = Calendar.school
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return periods.first {
            visible.contains($0.number) && minute >= $0.highlightMinute && minute < $0.endHour * 60 + $0.endMinute
        }?.number
    }

    static func isExtraPeriod(_ period: Int) -> Bool
    {
        period == noonPeriod || period == eveningPeriod
    }

    static func displayName(for period: Int) -> String
    {
        switch period
        {
        case noonPeriod:
            return "中午"
        case eveningPeriod:
            return "傍晚"
        default:
            return "第\(period)节"
        }
    }

    static func timeAxisTitle(for period: Int) -> String
    {
        isExtraPeriod(period) ? displayName(for: period) : "\(period)"
    }

    /// 按课表行合并连续重叠的课程，包括横跨中午或傍晚的课程。
    static func resolveConflicts<T: TimetableSlot>(forDay courses: [T]) -> [(winner: T, conflicts: [T])]
    {
        let slots = courses.compactMap { course -> (course: T, first: Int, last: Int)? in
            guard let first = displayOrder.firstIndex(of: course.start),
                  let last = displayOrder.firstIndex(of: course.endPeriod), first <= last else { return nil }
            return (course, first, last)
        }.sorted { $0.first < $1.first }

        var groups: [[T]] = []
        var lastRow = -1
        for slot in slots
        {
            if slot.first > lastRow { groups.append([]) }
            groups[groups.count - 1].append(slot.course)
            lastRow = max(lastRow, slot.last)
        }

        return groups.map { group in
            // 先尊重用户指定的优先级，再选节数更多的课，同节数时优先导入课程。
            let winner = group.dropFirst().reduce(group[0]) { a, b in
                if a.displayPriority != b.displayPriority { return a.displayPriority > b.displayPriority ? a : b }
                if a.step != b.step { return a.step > b.step ? a : b }
                return a.isManual ? b : a
            }
            return (winner, group.filter { $0.id != winner.id })
        }
    }

    static func displayPeriods(start: Int, end: Int) -> [Int]
    {
        guard let startIndex = displayOrder.firstIndex(of: start),
              let endIndex = displayOrder.firstIndex(of: end),
              startIndex <= endIndex
        else { return [] }

        return Array(displayOrder[startIndex...endIndex])
    }

    /// 普通课程可跨上午、下午或晚上；中午、晚上这两个附加时段只能单独选中。
    /// 这样教务导入的第 1–8 节、第 1–12 节课程可以保持原样编辑和保存。
    static func validEndPeriods(for start: Int) -> [Int]
    {
        if isExtraPeriod(start) { return [start] }
        guard (1 ... 12).contains(start) else { return [] }
        return Array(start ... 12)
    }

    static func isValidCourseRange(start: Int, end: Int) -> Bool
    {
        validEndPeriods(for: start).contains(end)
    }

    static func nextDisplayPeriod(after period: Int) -> Int?
    {
        guard let index = displayOrder.firstIndex(of: period),
              index + 1 < displayOrder.count
        else { return nil }

        return displayOrder[index + 1]
    }

    /// 新增时间段时，普通课程默认占用相邻两节；中午、晚上只占自身一行。
    static func defaultEndPeriod(for start: Int) -> Int
    {
        validEndPeriods(for: start).dropFirst().first ?? start
    }

    static func periodText(start: Int, end: Int) -> String
    {
        if start == end { return displayName(for: start) }

        // 只有普通节次可形成连续区间；中午和晚上始终是单独的时间段。
        if !isExtraPeriod(start), !isExtraPeriod(end)
        {
            return "第\(start)-\(end)节"
        }

        return "\(displayName(for: start))–\(displayName(for: end))"
    }
}
