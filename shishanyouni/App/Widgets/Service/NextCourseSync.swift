//
//  NextCourseSync.swift
//  shishanyouni
//
//  主 App 到桌面／锁屏“下节课”组件的同步器。
//

import Foundation
import WidgetKit

/// 将 App 的完整 `Course` 转换成桌面／锁屏“下节课”组件所需的绝对时间课程实例。
///
/// 同步 90 天候选数据，而 Widget 只展示未来 2 天。这样用户不开 App 时，
/// 某节更晚的课进入 2 天展示窗口后，Widget 仍能自己切换出来。
enum NextCourseSync
{
    private static let futureDays = 90
    private static let maximumItemCount = 300

    /// 课表导入、编辑、删除，以及 App 回到前台时调用。
    static func sync(
        courses: [Course],
        semesterStart: Date?,
        now: Date = .now
    )
    {
        guard let semesterStart else
        {
            clear()
            return
        }

        let items = makeItems(
            courses: courses,
            semesterStart: semesterStart,
            now: now
        )
        NextCourseWidgetShared.save(items)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetAppGroup.Kind.nextCourse)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetAppGroup.Kind.screenlockNextCourse)
    }

    /// App 回到前台时按当前学期刷新“下节课”组件。
    @MainActor
    static func syncCurrent()
    {
        let timetable = CurriculumStore.shared.currentTimetable
        sync(courses: timetable?.courses ?? [], semesterStart: timetable?.startDate)
    }

    static func clear()
    {
        NextCourseWidgetShared.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetAppGroup.Kind.nextCourse)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetAppGroup.Kind.screenlockNextCourse)
    }

    /// 独立为纯转换函数，便于用固定日期验证周次、两天窗口和节次边界。
    static func makeItems(
        courses: [Course],
        semesterStart: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> [WidgetNextCourse]
    {
        let startOfToday = calendar.startOfDay(for: now)
        let lastDay = calendar.date(byAdding: .day, value: futureDays, to: startOfToday) ?? startOfToday
        let dayCount = max(calendar.dateComponents([.day], from: startOfToday, to: lastDay).day ?? 0, 0)

        var items: [WidgetNextCourse] = []
        for offset in 0 ... dayCount
        {
            guard let candidateDay = calendar.date(byAdding: .day, value: offset, to: startOfToday) else
            {
                continue
            }

            let weekday = normalizedWeekday(for: candidateDay, calendar: calendar)
            let week = academicWeek(for: candidateDay, semesterStart: semesterStart, calendar: calendar)

            for course in courses
            {
                guard course.hasScheduledTime, course.day == weekday,
                      course.weekList.contains(week),
                      let startPeriod = CurriculumClassSchedule.period(number: course.start),
                      let endPeriod = CurriculumClassSchedule.period(number: course.endPeriod),
                      let startDate = date(
                        on: candidateDay,
                        hour: startPeriod.startHour,
                        minute: startPeriod.startMinute,
                        calendar: calendar
                      ),
                      let endDate = date(
                        on: candidateDay,
                        hour: endPeriod.endHour,
                        minute: endPeriod.endMinute,
                        calendar: calendar
                      ),
                      endDate > startDate
                else
                {
                    continue
                }

                let shortName = course.shortName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                items.append(
                    WidgetNextCourse(
                        id: "course-\(course.id)-\(startDate.timeIntervalSince1970)",
                        name: shortName.isEmpty ? course.name : shortName,
                        startDate: startDate,
                        endDate: endDate,
                        room: course.room,
                        teacher: course.teacher,
                        periodText: CurriculumClassSchedule.periodText(
                            start: course.start,
                            end: course.endPeriod
                        ),
                        // 下节课桌面／锁屏组件也必须遵循用户在课表中选定的优先级。
                        priority: course.priority
                    )
                )
            }
        }

        return Array(
            items
                .filter { $0.endDate > now }
                .sorted
                {
                    if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
                    return $0.id < $1.id
                }
                .prefix(maximumItemCount)
        )
    }

    private static func date(
        on day: Date,
        hour: Int,
        minute: Int,
        calendar: Calendar
    ) -> Date?
    {
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)
    }

    private static func academicWeek(for date: Date, semesterStart: Date, calendar: Calendar) -> Int
    {
        var mondayCalendar = calendar
        mondayCalendar.firstWeekday = 2
        let startComponents = mondayCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: semesterStart)
        let dateComponents = mondayCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)

        guard let semesterMonday = mondayCalendar.date(from: startComponents),
              let currentMonday = mondayCalendar.date(from: dateComponents)
        else
        {
            return 1
        }

        let difference = mondayCalendar.dateComponents([.weekOfYear], from: semesterMonday, to: currentMonday)
        return max((difference.weekOfYear ?? 0) + 1, 1)
    }

    private static func normalizedWeekday(for date: Date, calendar: Calendar) -> Int
    {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 ? 7 : weekday - 1
    }

}
