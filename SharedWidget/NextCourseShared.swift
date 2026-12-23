//
//  NextCourseShared.swift
//  shishanyouni
//
//  下节课 Widget 的跨 Target 数据模型与选择逻辑。
//

import Foundation

/// 主 App 写给下节课 Widget 的精简课程实例。
///
/// 课表中的 `Course` 只保存第几周、周几和第几节；这里已经还原为绝对时间，
/// 因此 Widget Extension 不必依赖主 App 的课程模型或节次计算逻辑。
struct WidgetNextCourse: Codable, Identifiable, Equatable
{
    let id: String
    let name: String
    let startDate: Date
    let endDate: Date
    let room: String?
    let teacher: String?
    let periodText: String
    /// 来自 App `Course.priority` 的展示优先级；nil 与 0 都表示未指定。
    let priority: Int?

    private enum CodingKeys: String, CodingKey
    {
        case id
        case name
        case startDate
        case endDate
        case room
        case teacher
        case periodText
        case priority
    }

    init(
        id: String,
        name: String,
        startDate: Date,
        endDate: Date,
        room: String?,
        teacher: String? = nil,
        periodText: String,
        priority: Int? = nil
    )
    {
        self.id = id
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
        self.room = room
        self.teacher = teacher
        self.periodText = periodText
        self.priority = priority
    }

    /// 兼容升级前已经写入 App Group 的课程数据。
    /// 旧版本没有 `teacher` 字段，缺失时按“暂无教师信息”处理，而不是让整份数据解码失败。
    init(from decoder: Decoder) throws
    {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        startDate = try container.decode(Date.self, forKey: .startDate)
        endDate = try container.decode(Date.self, forKey: .endDate)
        room = try container.decodeIfPresent(String.self, forKey: .room)
        teacher = try container.decodeIfPresent(String.self, forKey: .teacher)
        periodText = try container.decode(String.self, forKey: .periodText)
        // 旧版本的 App Group 数据没有 priority，缺失时按未指定处理。
        priority = try container.decodeIfPresent(Int.self, forKey: .priority)
    }

    /// 旧数据中的 nil 与新数据中的 0 语义完全相同：都没有手动优先级。
    var displayPriority: Int { priority ?? 0 }

    /// Widget 会预先渲染未来条目，日期文案必须相对条目的时间计算。
    func timeText(relativeTo reference: Date) -> String
    {
        let calendar = Calendar.school
        let today = calendar.startOfDay(for: reference)
        let day = calendar.startOfDay(for: startDate)
        let prefix: String
        switch calendar.dateComponents([.day], from: today, to: day).day
        {
        case 0: prefix = "今天"
        case 1: prefix = "明天"
        case 2: prefix = "后天"
        default: prefix = "\(calendar.component(.month, from: day))月\(calendar.component(.day, from: day))日"
        }
        let style = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone)
        return "\(prefix) \(startDate.formatted(style))–\(endDate.formatted(style))"
    }
}

/// 下节课 Widget 的 App Group 存储和展示选择逻辑。
///
/// 该类型只使用 Foundation，主 App 和 Widget Extension 可复用；
/// 调用 `WidgetCenter.reloadTimelines` 的动作留在 App 侧 `NextCourseSync`。
enum NextCourseWidgetShared
{
    /// “近 2 天”按当前时刻起的 48 小时计算。
    static let displayWindow: TimeInterval = 2 * 24 * 60 * 60

    static func save(_ courses: [WidgetNextCourse])
    {
        guard let data = try? JSONEncoder().encode(courses) else { return }
        WidgetAppGroup.defaults?.set(data, forKey: WidgetAppGroup.Key.nextCourseItems)
    }

    static func load() -> [WidgetNextCourse]?
    {
        guard let data = WidgetAppGroup.defaults?.data(forKey: WidgetAppGroup.Key.nextCourseItems) else
        {
            return nil
        }
        return try? JSONDecoder().decode([WidgetNextCourse].self, from: data)
    }

    static func clear()
    {
        WidgetAppGroup.defaults?.removeObject(forKey: WidgetAppGroup.Key.nextCourseItems)
    }

    /// 返回当前正在上课的课程；若没有，再返回未来 48 小时内最早开始的课程。
    ///
    /// 因此组件会在课程开始时由“下节课”切到“正在上课”，并以该课结束时间
    /// 作为下一次状态切换点。
    static func currentOrNextCourse(at date: Date, in courses: [WidgetNextCourse]) -> WidgetNextCourse?
    {
        if let currentCourse = courses
            .filter({ $0.startDate <= date && date < $0.endDate })
            .min(by: currentCourseComesBefore)
        {
            return currentCourse
        }

        return futureCourses(at: date, in: courses).min(by: nextCourseComesBefore)
    }

    private static func futureCourses(at date: Date, in courses: [WidgetNextCourse]) -> [WidgetNextCourse]
    {
        let windowEnd = date.addingTimeInterval(displayWindow)
        return courses.filter { $0.startDate > date && $0.startDate <= windowEnd }
    }

    private static func nextCourseComesBefore(_ lhs: WidgetNextCourse, _ rhs: WidgetNextCourse) -> Bool
    {
        if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
        if lhs.displayPriority != rhs.displayPriority { return lhs.displayPriority > rhs.displayPriority }
        return lhs.id < rhs.id
    }

    /// 返回从当前时刻起、未来两天内将要上的课程，供桌面中号组件显示三节。
    ///
    /// “正在上课”的课程属于小号／锁屏的当前状态，不占用这里的三个未来名额。
    /// 同时段的课程先按 priority 决出唯一项，保证中号与课表卡片展示一致。
    static func upcomingCourses(at date: Date, in courses: [WidgetNextCourse]) -> [WidgetNextCourse]
    {
        resolveOverlappingCourses(futureCourses(at: date, in: courses)).sorted(by: nextCourseComesBefore)
    }

    /// 下一次值得请求系统刷新时间线的时刻。
    ///
    /// - 正在上课：在下课时刷新，以便改显示下一门课。
    /// - 尚未开始的下节课：跨日时更新日期文案，开课时再改为“正在上课”。
    /// - 近 2 天无课、但之后有课：在该课进入 48 小时窗口时刷新。
    /// - 没有候选数据：最晚次日再检查一次，避免永久停在空状态。
    static func nextRefreshDate(after date: Date, in courses: [WidgetNextCourse]) -> Date
    {
        let midnight = Calendar.school.dateInterval(of: .day, for: date)?.end ?? date.addingTimeInterval(86400)
        if let course = currentOrNextCourse(at: date, in: courses)
        {
            return course.startDate <= date ? course.endDate : min(midnight, course.startDate)
        }

        let windowEnd = date.addingTimeInterval(displayWindow)
        if let followingCourse = courses
            .filter({ $0.startDate > windowEnd })
            .min(by: { $0.startDate < $1.startDate })
        {
            return followingCourse.startDate.addingTimeInterval(-displayWindow)
        }

        return midnight
    }

    /// 倒计时文字改用 `Text(timerInterval:)` 由系统自己走秒，不再需要 5 分钟一次的
    /// timeline 刷新。这里只在「目标时刻进入 24 小时倒计时窗口」这一刻返回一次刷新点，
    /// 让「X 天后」文案切换成自走计时；窗口内返回 nil。
    static func nextCountdownRefreshDate(after date: Date, for course: WidgetNextCourse?) -> Date?
    {
        guard let course else { return nil }
        let targetDate = course.startDate <= date ? course.endDate : course.startDate
        let countdownStart = targetDate.addingTimeInterval(-24 * 60 * 60)
        guard countdownStart > date, targetDate > date else { return nil }
        return countdownStart
    }

    /// 下一次请求 timeline 刷新的时间：只发生在真实状态变化点
    /// （开课 / 下课 / 跨日 / 进入 48h 窗口 / 进入 24h 倒计时窗口 / 订阅到期）。
    /// 不再按 5 分钟粒度刷新，一天的重载次数远小于 WidgetKit 预算。
    static func nextTimelineRefreshDate(
        after date: Date,
        in courses: [WidgetNextCourse],
        subscriptionExpiration: Date? = nil
    ) -> Date
    {
        let transition = nextRefreshDate(after: date, in: courses)
        let followingTransition = nextRefreshDate(after: transition, in: courses)
        let countdownStart = nextCountdownRefreshDate(after: date, for: currentOrNextCourse(at: date, in: courses))
        let candidates = [followingTransition, subscriptionExpiration, countdownStart].compactMap { $0 }
        return candidates.min() ?? followingTransition
    }

    private static func currentCourseComesBefore(_ lhs: WidgetNextCourse, _ rhs: WidgetNextCourse) -> Bool
    {
        // 用户明确选中的课程先显示；未选择时保留原有“更早下课优先”的结果。
        if lhs.displayPriority != rhs.displayPriority
        {
            return lhs.displayPriority > rhs.displayPriority
        }
        if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
        return lhs.id < rhs.id
    }

    private static func resolveOverlappingCourses(_ courses: [WidgetNextCourse]) -> [WidgetNextCourse]
    {
        // 同一时段只显示一门。相邻课程在同一时刻交接时不算重叠。
        var winners: [WidgetNextCourse] = []
        var groupEnd = Date.distantPast
        for course in courses.sorted(by: { $0.startDate < $1.startDate })
        {
            if course.startDate >= groupEnd || winners.isEmpty
            {
                winners.append(course)
            }
            else if let previous = winners.last, currentCourseComesBefore(course, previous)
            {
                winners[winners.count - 1] = course
            }
            groupEnd = max(groupEnd, course.endDate)
        }
        return winners
    }
}
