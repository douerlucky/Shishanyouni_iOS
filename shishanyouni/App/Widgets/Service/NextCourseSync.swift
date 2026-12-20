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
        if let semesterStart
        {
            NextCourseWidgetShared.save(makeItems(courses: courses, semesterStart: semesterStart, now: now))
        }
        else
        {
            NextCourseWidgetShared.clear()
        }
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

    /// 独立为纯转换函数，便于用固定日期验证周次、两天窗口和节次边界。
    static func makeItems(
        courses: [Course],
        semesterStart: Date,
        now: Date,
        calendar: Calendar = .school
    ) -> [WidgetNextCourse]
    {
        let lastDay = calendar.date(byAdding: .day, value: futureDays, to: now) ?? now
        let occurrences = CourseOccurrence.upcoming(
            for: courses, semesterStart: semesterStart, now: now, through: lastDay, calendar: calendar
        )
        let items = occurrences.map { item in
            let course = item.course
            return WidgetNextCourse(
                id: "course-\(course.id)-\(item.startDate.timeIntervalSince1970)",
                name: course.displayName,
                startDate: item.startDate,
                endDate: item.endDate,
                room: course.room,
                teacher: course.teacher,
                periodText: CurriculumClassSchedule.periodText(start: course.start, end: course.endPeriod),
                priority: course.priority
            )
        }
        return Array(items.sorted {
            if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
            return $0.id < $1.id
        }.prefix(maximumItemCount))
    }
}
